//! Unordered access to block-compressed textures the title placed in its
//! memory itself.
//!
//! The title compresses textures on the GPU: a compute program writes one
//! block (a `uint2` for 8-byte blocks, a `uint4` for 16-byte ones) per 4x4
//! texels through an unordered-access view whose format is the texture's own
//! BC format. The host has no unordered access to a BC texture, so such a
//! view was made null and every block it wrote was lost: textures came out
//! with stale blocks (black car trunks, decals in blocks).
//!
//! Each such view (address, resource description, level) gets a "shadow"
//! here instead: a host texture of one texel per block, in the unsigned
//! integer format of the block's size, and the view is made on it. After a
//! dispatch that has the view bound, the shadow's texels are copied into the
//! level of the BC texture shader views of that memory read
//! (`crate::resource::texture_at`), through a buffer: texture to buffer as
//! the integer format lays it out, then buffer to texture as the BC format
//! does (the same bytes, one block per texel). No view casts the format and
//! no copy between the two texture formats is asked for: neither is
//! guaranteed between BC and integer formats.
//!
//! `VICTORY_BC_UAV=0`: such views are null again, as before.

use std::collections::HashMap;
use std::sync::{Arc, Mutex};

use windows::Win32::Graphics::Direct3D12::*;
use windows::Win32::Graphics::Dxgi::Common::*;

use crate::host::HostList;

/// Whether shadows are made (`VICTORY_BC_UAV=0`: not).
pub(crate) fn on() -> bool {
    static ON: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
    *ON.get_or_init(|| std::env::var_os("VICTORY_BC_UAV").is_none_or(|v| v != "0"))
}

/// The bytes of one 4x4 block of DXGI format `format`, if it is a
/// block-compressed one: 8 for the BC1 and BC4 families, 16 for BC2, BC3,
/// BC5, BC6H and BC7 (typeless, unorm, srgb, snorm, uf16 and sf16 alike).
pub(crate) fn block_bytes(format: u32) -> Option<u32> {
    match format {
        // BC1, BC4.
        70..=72 | 79..=81 => Some(8),
        // BC2, BC3, BC5; BC6H, BC7.
        73..=78 | 82..=84 | 94..=99 => Some(16),
        _ => None,
    }
}

/// The unsigned integer format a shadow of blocks of `bytes` bytes has: one
/// texel per block.
pub(crate) fn block_format(bytes: u32) -> Option<DXGI_FORMAT> {
    match bytes {
        8 => Some(DXGI_FORMAT_R32G32_UINT),
        16 => Some(DXGI_FORMAT_R32G32B32A32_UINT),
        _ => None,
    }
}

/// Level `mip` of a texture `width` x `height` texels, in whole blocks.
pub(crate) fn mip_blocks(width: u64, height: u32, mip: u32) -> (u32, u32) {
    let w = (width >> mip.min(63)).max(1);
    let h = (height.checked_shr(mip).unwrap_or(0)).max(1);
    (w.div_ceil(4) as u32, h.div_ceil(4))
}

/// What a placed unordered view of a BC texture is, if a shadow can stand
/// in for it: the key of its shadow, its block bytes and level, and the
/// level's size in blocks. Only one level of a 2D texture of one layer,
/// viewed as a 2D texture.
pub(crate) fn shape(resource: &[u32; 14], desc: &[u32; 16]) -> Option<(Key, u32, u32, (u32, u32))> {
    const TEXTURE2D: u32 = 3;
    const UAV_TEXTURE2D: u32 = 4;
    if resource[0] != TEXTURE2D || desc[1] != UAV_TEXTURE2D {
        return None;
    }
    // Depth or layers in the low half, levels in the high.
    let (layers, levels) = (resource[7] & 0xffff, (resource[7] >> 16).max(1));
    if layers != 1 {
        return None;
    }
    let bytes = block_bytes(resource[8])?;
    // The view's level (`MipSlice`); its plane must be the first. The title
    // gives these views with the default component mapping in word 2, laid
    // out as shader views are: then the level is word 4
    // (`crate::descriptor::placed_view_words`).
    let (mip, plane) = if desc[2] == MAPPING { (desc[4], 0) } else { (desc[2], desc[3]) };
    if mip >= levels || plane != 0 {
        return None;
    }
    let width = u64::from(resource[4]) | u64::from(resource[5]) << 32;
    let address = u64::from(desc[10]) | u64::from(desc[11]) << 32;
    // (Words 1 and 13 are the filler of the description's layout, not part
    // of what a texture is: `crate::resource::texture_at`.)
    let mut words = *resource;
    words[1] = 0;
    words[13] = 0;
    Some(((address, words, mip), bytes, mip, mip_blocks(width, resource[6], mip)))
}

/// The default component mapping (`D3D12_DEFAULT_SHADER_4_COMPONENT_MAPPING`).
const MAPPING: u32 = 0x1688;

/// A shadow's key: the address, resource description words and level.
pub(crate) type Key = (u64, [u32; 14], u32);

/// A host texture of one texel per block of one level of a BC texture the
/// title placed, and the buffer its texels go through into that texture.
pub(crate) struct Shadow {
    pub(crate) texture: ID3D12Resource,
    buffer: ID3D12Resource,
    /// The shadow's texels in the buffer, as its integer format lays them
    /// out; the BC format's layout is the same bytes.
    rows: D3D12_PLACED_SUBRESOURCE_FOOTPRINT,
    /// The title's resource description (as words) and where it placed it.
    resource: [u32; 14],
    address: u64,
    mip: u32,
}

// SAFETY: device-local resources only lists record copies with.
unsafe impl Send for Shadow {}
// SAFETY: as above.
unsafe impl Sync for Shadow {}

/// The shadows, by key: kept for the run (lists that name them hold them
/// too), as the copy buffers of `crate::texture::alias` are.
static SHADOWS: Mutex<Option<HashMap<Key, Arc<Shadow>>>> = Mutex::new(None);

/// Whether any shadow was made: dispatches look for theirs only then.
static ANY: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);

/// Shadows made since the start.
static MADE: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);

/// The unordered-access view to make for the title's placed view `desc` of
/// the texture `resource` (as words), and the shadow it is made on: made
/// now if this is the first such view. `None` if it is not a view a shadow
/// stands in for, or the shadow cannot be made.
pub(crate) fn view(resource: &[u32; 14], desc: &[u32; 16]) -> Option<(ID3D12Resource, D3D12_UNORDERED_ACCESS_VIEW_DESC)> {
    if !on() {
        return None;
    }
    let (key, bytes, mip, (columns, rows)) = shape(resource, desc)?;
    let format = block_format(bytes)?;
    let uav = D3D12_UNORDERED_ACCESS_VIEW_DESC {
        Format: format,
        ViewDimension: D3D12_UAV_DIMENSION_TEXTURE2D,
        Anonymous: D3D12_UNORDERED_ACCESS_VIEW_DESC_0 {
            Texture2D: D3D12_TEX2D_UAV { MipSlice: 0, PlaneSlice: 0 },
        },
    };
    let mut map = SHADOWS.lock().unwrap_or_else(|e| e.into_inner());
    let map = map.get_or_insert_with(HashMap::new);
    if let Some(shadow) = map.get(&key) {
        return Some((shadow.texture.clone(), uav));
    }
    let host = crate::host::host()?;
    let tex = D3D12_RESOURCE_DESC {
        Dimension: D3D12_RESOURCE_DIMENSION_TEXTURE2D,
        Alignment: 0,
        Width: u64::from(columns),
        Height: rows,
        DepthOrArraySize: 1,
        MipLevels: 1,
        Format: format,
        SampleDesc: DXGI_SAMPLE_DESC { Count: 1, Quality: 0 },
        Layout: D3D12_TEXTURE_LAYOUT_UNKNOWN,
        Flags: D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS,
    };
    let heap = D3D12_HEAP_PROPERTIES {
        Type: D3D12_HEAP_TYPE_DEFAULT,
        ..Default::default()
    };
    let mut texture: Option<ID3D12Resource> = None;
    // SAFETY: plain creation of a device-local texture. It rests in the
    // unordered-access state between copies.
    let made = unsafe {
        host.device.CreateCommittedResource(
            &heap,
            D3D12_HEAP_FLAG_NONE,
            &tex,
            D3D12_RESOURCE_STATE_UNORDERED_ACCESS,
            None,
            &mut texture,
        )
    };
    let texture = match (made, texture) {
        (Ok(()), Some(texture)) => texture,
        (made, _) => {
            tracing::warn!(error = ?made.err(), columns, rows, format = format.0, "no shadow for a placed BC texture's unordered view");
            return None;
        }
    };
    let mut footprint = D3D12_PLACED_SUBRESOURCE_FOOTPRINT::default();
    let mut total = 0u64;
    // SAFETY: a plain query; the out pointers are ours.
    unsafe {
        host.device
            .GetCopyableFootprints(&tex, 0, 1, 0, Some(&mut footprint), None, None, Some(&mut total))
    };
    if total == 0 {
        return None;
    }
    let buffer = host.uav_buffer(total)?;
    crate::host::name(&texture, || format!("BC shadow {columns}x{rows} blocks f{} mip {mip}", resource[8]));
    crate::host::name(&buffer, || format!("BC shadow copy {total:#x}"));
    // All of the texture's levels on the host from the start: a host copy
    // made from a later level would be replaced, and filled from title
    // memory, which the shadow's blocks never reach.
    let address = key.0;
    if let Some(this) = crate::resource::texture_at(address, resource) {
        crate::resource::want_level(this, 0);
    }
    map.insert(
        key,
        Arc::new(Shadow {
            texture: texture.clone(),
            buffer,
            rows: footprint,
            resource: *resource,
            address,
            mip,
        }),
    );
    ANY.store(true, std::sync::atomic::Ordering::Relaxed);
    let made = MADE.fetch_add(1, std::sync::atomic::Ordering::Relaxed) + 1;
    if made <= 8 || made.is_power_of_two() {
        tracing::info!(
            shadows = made,
            address = format_args!("{address:#x}"),
            width = resource[4],
            height = resource[6],
            format = resource[8],
            mip,
            columns,
            rows,
            "placed BC texture's unordered view made on a shadow of its blocks (VICTORY_BC_UAV)"
        );
    }
    Some((texture, uav))
}

/// Whether any shadow was made (a cheap test before a dispatch looks).
pub(crate) fn any() -> bool {
    ANY.load(std::sync::atomic::Ordering::Relaxed)
}

/// A dispatch that had `view` bound for unordered access was recorded in
/// `list`: if it is a view a shadow stands in for, what the dispatch wrote
/// to the shadow is copied into the level of the BC texture shader views of
/// that memory read.
pub(crate) fn written(list: &HostList, view: &crate::descriptor::View) {
    const COPY_DEST: u32 = 0x400;
    let crate::descriptor::View::Placed(true, resource, desc) = view else {
        return;
    };
    let Some((key, ..)) = shape(resource, desc) else {
        return;
    };
    let shadow = {
        let map = SHADOWS.lock().unwrap_or_else(|e| e.into_inner());
        match map.as_ref().and_then(|m| m.get(&key)) {
            Some(shadow) => shadow.clone(),
            None => return,
        }
    };
    let Some(this) = crate::resource::texture_at(shadow.address, &shadow.resource) else {
        return;
    };
    let Some(copy) = crate::resource::host_copy(this) else {
        return;
    };
    let to = &copy.texture;
    // A host copy of levels from `base` on (`crate::resource::held_only`):
    // the level's place in it, if it has the level.
    let Some(sub) = shadow.mip.checked_sub(copy.base) else {
        return;
    };
    // SAFETY: a live resource.
    let of_to = unsafe { to.GetDesc() };
    if sub >= u32::from(of_to.MipLevels) || of_to.DepthOrArraySize != 1 {
        return;
    }
    // The texture's other levels: what title memory holds, once, before the
    // first write of the host (as a copy into a title texture does); from
    // then on its host copy is not made again from title memory.
    if crate::texture::title_written(to) && !crate::texture::host_wrote(this as usize) {
        crate::texture::upload(list, this, to);
    }
    // A texture made level by level gets the level's memory ahead of this
    // list (`crate::tiles`).
    crate::texture::card_writes(list, this, to, Some(sub));
    crate::texture::host_written(this);
    crate::list::ensure_state(list, this, COPY_DEST);
    // The level's own size (a level smaller than a block takes part of one).
    let width = ((of_to.Width >> sub).max(1)) as u32;
    let height = (of_to.Height >> sub).max(1);
    let mut as_bc = shadow.rows;
    as_bc.Footprint.Format = of_to.Format;
    as_bc.Footprint.Width = shadow.rows.Footprint.Width * 4;
    as_bc.Footprint.Height = shadow.rows.Footprint.Height * 4;
    let rows = |footprint: &D3D12_PLACED_SUBRESOURCE_FOOTPRINT| D3D12_TEXTURE_COPY_LOCATION {
        // SAFETY: a borrowed pointer the location never releases.
        pResource: unsafe { std::mem::transmute_copy(&shadow.buffer) },
        Type: D3D12_TEXTURE_COPY_TYPE_PLACED_FOOTPRINT,
        Anonymous: D3D12_TEXTURE_COPY_LOCATION_0 {
            PlacedFootprint: *footprint,
        },
    };
    let part = |texture: &ID3D12Resource, index: u32| D3D12_TEXTURE_COPY_LOCATION {
        // SAFETY: as above.
        pResource: unsafe { std::mem::transmute_copy(texture) },
        Type: D3D12_TEXTURE_COPY_TYPE_SUBRESOURCE_INDEX,
        Anonymous: D3D12_TEXTURE_COPY_LOCATION_0 {
            SubresourceIndex: index,
        },
    };
    let level = D3D12_BOX {
        left: 0,
        top: 0,
        front: 0,
        right: width.min(as_bc.Footprint.Width),
        bottom: height.min(as_bc.Footprint.Height),
        back: 1,
    };
    let (common, read, written, unordered) = (
        D3D12_RESOURCE_STATE_COMMON,
        D3D12_RESOURCE_STATE_COPY_SOURCE,
        D3D12_RESOURCE_STATE_COPY_DEST,
        D3D12_RESOURCE_STATE_UNORDERED_ACCESS,
    );
    #[cfg(feature = "diagnostics")]
    list.note_op(|| format!("BC shadow copy into {this:?} level {} ({sub} on the host)", shadow.mip));
    // SAFETY: an open list and live resources. The shadow rests in the
    // unordered-access state and the buffer in the common one between
    // copies (as `crate::texture::alias`'s); the transition out of unordered
    // access waits for the dispatch's writes.
    unsafe {
        list.list.ResourceBarrier(&[
            crate::host::transition(&shadow.texture, unordered, read),
            crate::host::transition(&shadow.buffer, common, written),
        ]);
        list.list
            .CopyTextureRegion(&rows(&shadow.rows), 0, 0, 0, &part(&shadow.texture, 0), None);
        list.list
            .ResourceBarrier(&[crate::host::transition(&shadow.buffer, written, read)]);
        list.list
            .CopyTextureRegion(&part(to, sub), 0, 0, 0, &rows(&as_bc), Some(&level));
        list.list.ResourceBarrier(&[
            crate::host::transition(&shadow.buffer, read, common),
            crate::host::transition(&shadow.texture, read, unordered),
        ]);
    }
    list.keep(&shadow.texture);
    list.keep(&shadow.buffer);
    COPIED.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
}

/// Copies of shadows into their textures since the start.
pub(crate) static COPIED: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn bc_block_bytes_and_formats() {
        for f in [70, 71, 72, 79, 80, 81] {
            assert_eq!(block_bytes(f), Some(8), "format {f}");
        }
        for f in [73, 74, 75, 76, 77, 78, 82, 83, 84, 94, 95, 96, 97, 98, 99] {
            assert_eq!(block_bytes(f), Some(16), "format {f}");
        }
        for f in [0, 28, 69, 85, 87, 93, 100] {
            assert_eq!(block_bytes(f), None, "format {f}");
        }
        assert_eq!(block_format(8), Some(DXGI_FORMAT_R32G32_UINT));
        assert_eq!(block_format(16), Some(DXGI_FORMAT_R32G32B32A32_UINT));
        assert_eq!(block_format(4), None);
    }

    #[test]
    fn bc_mip_blocks() {
        assert_eq!(mip_blocks(1024, 1024, 0), (256, 256));
        assert_eq!(mip_blocks(1024, 512, 1), (128, 64));
        assert_eq!(mip_blocks(128, 128, 5), (1, 1));
        // Levels smaller than a block, and past the last: one block.
        assert_eq!(mip_blocks(128, 128, 6), (1, 1));
        assert_eq!(mip_blocks(128, 128, 40), (1, 1));
        assert_eq!(mip_blocks(20, 12, 0), (5, 3));
        assert_eq!(mip_blocks(20, 12, 1), (3, 2));
    }

    #[test]
    fn bc_shape_of_the_logged_view() {
        // A view from the log: BC7 sRGB 1024x1024, nine levels, level 0.
        let resource = [3, 7, 0, 0, 1024, 0, 1024, 589825, 99, 1, 0, 266, 3145728, 9];
        let mut desc = [0u32; 16];
        desc[..10].copy_from_slice(&[99, 4, 5768, 0, 0, 15, 0, 0, 0, 0]);
        desc[10] = 0x1000;
        desc[11] = 0x2;
        // Word 2 is the component mapping: the level is word 4.
        let (_, bytes, mip, blocks) = shape(&resource, &desc).expect("a shape");
        assert_eq!((bytes, mip, blocks), (16, 0, (256, 256)));
        desc[4] = 2;
        assert_eq!(shape(&resource, &desc).map(|s| (s.2, s.3)), Some((2, (64, 64))));
        // The plain layout: the level in word 2.
        desc[..10].copy_from_slice(&[99, 4, 3, 0, 0, 0, 0, 0, 0, 0]);
        let (key, bytes, mip, blocks) = shape(&resource, &desc).expect("a shape");
        assert_eq!((bytes, mip, blocks), (16, 3, (32, 32)));
        // A level past the texture's: none.
        desc[2] = 9;
        assert!(shape(&resource, &desc).is_none());
        desc[2] = 3;
        assert_eq!(key.0, 0x2_0000_1000);
        // The filler words are not part of the key.
        assert_eq!((key.1[1], key.1[13]), (0, 0));
        // An array, a buffer view, a non-BC texture: none.
        let mut array = resource;
        array[7] = (9 << 16) | 6;
        assert!(shape(&array, &desc).is_none());
        let mut plain = resource;
        plain[8] = 28;
        assert!(shape(&plain, &desc).is_none());
        let mut buffer_view = desc;
        buffer_view[1] = 1;
        assert!(shape(&resource, &buffer_view).is_none());
    }
}
