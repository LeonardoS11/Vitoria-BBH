//! With `VICTORY_DIRTY_BITMAP` off (the default) the translator emits the
//! same DXIL as before the dirty-page bitmap (trustno1 #849 759e189) was
//! ported: the programs of `dirty_tests` (every store and atomic form the
//! bitmap instruments: raw, narrow, structured, root, global, heap) lowered
//! here hash as they did with the translator before the port (pre/r27 at
//! 22f692d1, the same test run there).

use super::lower;
use crate::native::{
    ComputeIo, HwStage, NativeProgram, ResourceType, RootParam, RootType, StageIo, UsedResource,
};
use crate::{io, ir, resource, structure};

const S_ENDPGM: u32 = 0xBF81_0000;

const fn s_mov_b32(sdst: u8, src0: u8) -> u32 {
    0xBE80_0000 | (sdst as u32) << 16 | 0x03 << 8 | src0 as u32
}

const fn s_mov_lit(sdst: u8, lit: u32) -> [u32; 2] {
    [s_mov_b32(sdst, 0xFF), lit]
}

const fn v_mov_sgpr(vdst: u8, sgpr: u8) -> u32 {
    0x7E00_0200 | (vdst as u32) << 17 | sgpr as u32
}

const fn v_mov_lit(vdst: u8, lit: u32) -> [u32; 2] {
    [0x7E00_02FF | (vdst as u32) << 17, lit]
}

const fn s_load_dwordx4_off(dst: u8, base: u8, byte_off: u32) -> [u32; 2] {
    [
        0xF408_0000 | (dst as u32) << 6 | (base as u32 >> 1),
        0xFA00_0000 | (byte_off & 0x1F_FFFF),
    ]
}

/// MUBUF with `offen` (VGPR byte offset in `vaddr`, plus 12-bit `inst_off`).
const fn mubuf_offen(op: u8, vdata: u8, vaddr: u8, srsrc: u8, inst_off: u16, glc: bool) -> [u32; 2] {
    [
        0x38 << 26 | (op as u32) << 18 | ((glc as u32) << 14) | 1 << 12 | (inst_off as u32 & 0xFFF),
        0x80 << 24 | ((srsrc as u32 >> 2) & 0x1F) << 16 | (vdata as u32) << 8 | vaddr as u32,
    ]
}

/// GLOBAL instruction (`saddr = NULL`, 64-bit VGPR address in `v[vaddr:vaddr+1]`).
const fn global_op(op: u8, vdst: u8, vdata: u8, vaddr: u8, offset: i16, glc: bool) -> [u32; 2] {
    [
        0x37 << 26 | (op as u32) << 18 | ((glc as u32) << 16) | 2 << 14 | (offset as u16 as u32 & 0xFFF),
        (vdst as u32) << 24 | 0x7D << 16 | (vdata as u32) << 8 | vaddr as u32,
    ]
}

/// The DXIL `native` lowers to, as `lower::lower` returns it (unsigned).
fn dxil(native: &NativeProgram) -> (Vec<u8>, Vec<u8>) {
    let p = ir::build(&native.code, native.wave64, native.vgprs).expect("ir::build");
    let st = structure::structure(&p).expect("structure");
    let res =
        resource::track(&p, &native.layout, native.stage, Some(&st)).expect("resource::track");
    let io = io::raise(&p, native).expect("io::raise");
    let lowered = lower::lower(&lower::Parts {
        native,
        p: &p,
        st: &st,
        io: &io,
        res: &res,
        inputs: Vec::new(),
        outputs: Vec::new(),
        prims: Vec::new(),
        mesh_stride: 0,
    })
    .expect("lower");
    (lowered.dxil, lowered.root_uavs)
}

fn fnv(bytes: &[u8]) -> u64 {
    bytes.iter().fold(0xcbf2_9ce4_8422_2325u64, |h, &b| (h ^ u64::from(b)).wrapping_mul(0x100_0000_01b3))
}

#[allow(clippy::too_many_lines)]
fn programs() -> Vec<(&'static str, NativeProgram)> {
    let table = {
    let mut words = vec![s_mov_b32(5, 0x80)];
    // Two table UAVs: UAV 0 at table dword 0, UAV 1 at table dword 8.
    words.extend_from_slice(&s_load_dwordx4_off(8, 4, 0));
    words.extend_from_slice(&s_load_dwordx4_off(12, 4, 32));
    // v1 = s0 (offset in UAV 0), v2 = s1 (offset in UAV 1)
    words.push(v_mov_sgpr(1, 0));
    words.push(v_mov_sgpr(2, 1));
    // v[4:7] = payload
    for (k, val) in [0xAA00_0001u32, 0xAA00_0002, 0xAA00_0003, 0xAA00_0004].into_iter().enumerate() {
        words.extend_from_slice(&v_mov_lit(4 + k as u8, val));
    }
    // buffer_store_dword v4, v1, s[8:11], 0 offen
    words.extend_from_slice(&mubuf_offen(0x1C, 4, 1, 8, 0, false));
    // buffer_store_dwordx4 v[4:7], v2, s[12:15], 0 offen
    words.extend_from_slice(&mubuf_offen(0x1E, 4, 2, 12, 0, false));
    words.push(S_ENDPGM);

    let native = NativeProgram {
        stage: HwStage::Cs,
        wave64: false,
        vgprs: 10,
        layout: vec![
            RootParam {
                root: RootType::Constants,
                table_offset_dwords: 0,
                sgprs: 4,
                base_register: 0,
                user_data: 0,
                slot: 0,
            },
            RootParam {
                root: RootType::Table,
                table_offset_dwords: 0,
                sgprs: 1,
                base_register: 0,
                user_data: 4,
                slot: 1,
            },
        ],
        used: vec![
            UsedResource {
                kind: ResourceType::Uav,
                root: RootType::Table,
                table_offset_dwords: 0,
                lower_bound: 0,
                stride: 0,
                dwords: 4,
                user_data: 4,
                slot: 1,
            },
            UsedResource {
                kind: ResourceType::Uav,
                root: RootType::Table,
                table_offset_dwords: 8,
                lower_bound: 1,
                stride: 0,
                dwords: 4,
                user_data: 4,
                slot: 1,
            },
        ],
        io: StageIo::Cs(ComputeIo {
            rsrc2: 5 << 1,
            threads: [1, 1, 1],
        }),
        code: words.iter().flat_map(|w| w.to_le_bytes()).collect(),
    };

        native
    };
    let narrow = {
    let mut words = vec![s_mov_b32(5, 0x80)];
    words.extend_from_slice(&s_load_dwordx4_off(8, 4, 0));
    // v1 = s0 (byte store offset), v2 = s1 (short store offset), v3 = s2 (atomic offset)
    words.push(v_mov_sgpr(1, 0));
    words.push(v_mov_sgpr(2, 1));
    words.push(v_mov_sgpr(3, 2));
    words.extend_from_slice(&v_mov_lit(4, 0xAB));
    words.extend_from_slice(&v_mov_lit(5, 0xBEEF));
    words.extend_from_slice(&v_mov_lit(6, 7));
    words.extend_from_slice(&v_mov_lit(7, 99)); // cmpswap new
    words.extend_from_slice(&v_mov_lit(8, 7)); // cmpswap compare
    // buffer_store_byte v4, v1, s[8:11], 0 offen (op 0x18)
    words.extend_from_slice(&mubuf_offen(0x18, 4, 1, 8, 0, false));
    // buffer_store_short v5, v2, s[8:11], 0 offen (op 0x1A)
    words.extend_from_slice(&mubuf_offen(0x1A, 5, 2, 8, 0, false));
    // buffer_atomic_add v6, v3, s[8:11], 0 offen (op 0x32)
    words.extend_from_slice(&mubuf_offen(0x32, 6, 3, 8, 0, false));
    // buffer_atomic_cmpswap v[7:8], v3, s[8:11], 0 offen (op 0x31)
    words.extend_from_slice(&mubuf_offen(0x31, 7, 3, 8, 0, false));
    words.push(S_ENDPGM);

    let native = NativeProgram {
        stage: HwStage::Cs,
        wave64: false,
        vgprs: 10,
        layout: vec![
            RootParam {
                root: RootType::Constants,
                table_offset_dwords: 0,
                sgprs: 4,
                base_register: 0,
                user_data: 0,
                slot: 0,
            },
            RootParam {
                root: RootType::Table,
                table_offset_dwords: 0,
                sgprs: 1,
                base_register: 0,
                user_data: 4,
                slot: 1,
            },
        ],
        used: vec![UsedResource {
            kind: ResourceType::Uav,
            root: RootType::Table,
            table_offset_dwords: 0,
            lower_bound: 0,
            stride: 0,
            dwords: 4,
            user_data: 4,
            slot: 1,
        }],
        io: StageIo::Cs(ComputeIo {
            rsrc2: 5 << 1,
            threads: [1, 1, 1],
        }),
        code: words.iter().flat_map(|w| w.to_le_bytes()).collect(),
    };

        native
    };
    let root = {
    let mut words = Vec::new();
    // Build synthetic descriptor in s[4:7] around root UAV in s[0:1].
    words.push(s_mov_b32(4, 0));
    words.push(s_mov_b32(5, 1));
    words.push(s_mov_b32(6, 0xC1)); // -1
    words.extend_from_slice(&s_mov_lit(7, 0x1101_4FAC));
    // v1 = s2 (runtime byte offset), v[4:5] = 2 dwords
    words.push(v_mov_sgpr(1, 2));
    words.extend_from_slice(&v_mov_lit(4, 0x1234_5678));
    words.extend_from_slice(&v_mov_lit(5, 0x9ABC_DEF0));
    // buffer_store_dwordx2 v[4:5], v1, s[4:7], 0 offen (op 0x1D, 8 bytes)
    words.extend_from_slice(&mubuf_offen(0x1D, 4, 1, 4, 0, false));
    words.push(S_ENDPGM);

    let native = NativeProgram {
        stage: HwStage::Cs,
        wave64: false,
        vgprs: 8,
        layout: vec![
            RootParam {
                root: RootType::Descriptor,
                table_offset_dwords: 0,
                sgprs: 2,
                base_register: 0,
                user_data: 0,
                slot: 0,
            },
            RootParam {
                root: RootType::Constants,
                table_offset_dwords: 0,
                sgprs: 2,
                base_register: 0,
                user_data: 2,
                slot: 1,
            },
        ],
        used: vec![UsedResource {
            kind: ResourceType::Uav,
            root: RootType::Descriptor,
            table_offset_dwords: 0,
            lower_bound: 0,
            stride: 1,
            dwords: 2,
            user_data: 0,
            slot: 0,
        }],
        io: StageIo::Cs(ComputeIo {
            rsrc2: 4 << 1,
            threads: [1, 1, 1],
        }),
        code: words.iter().flat_map(|w| w.to_le_bytes()).collect(),
    };

        native
    };
    let global = {
    let mut words = vec![
        v_mov_sgpr(2, 0),
        v_mov_sgpr(3, 1),
        v_mov_sgpr(4, 2),
        v_mov_sgpr(5, 3),
    ];
    for (k, val) in [0x11u32, 0x22, 0x33, 0x44].into_iter().enumerate() {
        words.extend_from_slice(&v_mov_lit(6 + k as u8, val));
    }
    words.extend_from_slice(&v_mov_lit(10, 5));
    // global_store_dwordx4 v[2:3], v[6:9], off (op 0x1E)
    words.extend_from_slice(&global_op(0x1E, 0, 6, 2, 0, false));
    // global_atomic_add v[4:5], v10, off (op 0x32)
    words.extend_from_slice(&global_op(0x32, 0, 10, 4, 0, false));
    words.push(S_ENDPGM);

    let native = NativeProgram {
        stage: HwStage::Cs,
        wave64: false,
        vgprs: 12,
        layout: vec![RootParam {
            root: RootType::Constants,
            table_offset_dwords: 0,
            sgprs: 4,
            base_register: 0,
            user_data: 0,
            slot: 0,
        }],
        used: Vec::new(),
        io: StageIo::Cs(ComputeIo {
            rsrc2: 4 << 1,
            threads: [1, 1, 1],
        }),
        code: words.iter().flat_map(|w| w.to_le_bytes()).collect(),
    };

        native
    };
    let tight = {
    let mut words = vec![
        s_mov_b32(61, 0x80),
        v_mov_sgpr(1, 58), // touches constant dword 58 -> index 58 -> 60 dwords rounded to 60/64
    ];
    words.extend_from_slice(&s_load_dwordx4_off(64, 60, 0));
    words.extend_from_slice(&mubuf_offen(0x1C, 1, 0, 64, 0, false));
    words.push(S_ENDPGM);

    let tight = NativeProgram {
        stage: HwStage::Cs,
        wave64: false,
        vgprs: 4,
        layout: vec![
            RootParam {
                root: RootType::Constants,
                table_offset_dwords: 0,
                sgprs: 60,
                base_register: 0,
                user_data: 0,
                slot: 0,
            },
            RootParam {
                root: RootType::Table,
                table_offset_dwords: 0,
                sgprs: 1,
                base_register: 0,
                user_data: 60,
                slot: 1,
            },
        ],
        used: vec![UsedResource {
            kind: ResourceType::Uav,
            root: RootType::Table,
            table_offset_dwords: 0,
            lower_bound: 0,
            stride: 0,
            dwords: 4,
            user_data: 60,
            slot: 1,
        }],
        io: StageIo::Cs(ComputeIo {
            rsrc2: 61 << 1,
            threads: [1, 1, 1],
        }),
        code: words.iter().flat_map(|w| w.to_le_bytes()).collect(),
    };
        tight
    };
    let heap = {
    let dyn_words = [
        s_mov_b32(2, 1), // s2 = heap base (s1)
        s_mov_b32(3, 0x80),
        0x3404_0085, // v_lshlrev_b32 v2, 5, v0
        0x7E08_0502, // v_readfirstlane_b32 s4, v2
        0xF408_0201, // s_load_dwordx4 s[8:11], s[2:3], s4
        0x0800_0000,
        0x7E02_0287, // v_mov_b32 v1, 7
        0xE070_0000, // buffer_store_dword v1, off, s[8:11], 0
        0x8002_0100,
        S_ENDPGM,
    ];
    let dyn_prog = NativeProgram {
        stage: HwStage::Cs,
        wave64: false,
        vgprs: 4,
        layout: vec![
            RootParam {
                root: RootType::Constants,
                table_offset_dwords: 0,
                sgprs: 1,
                base_register: 0,
                user_data: 0,
                slot: 0,
            },
            RootParam {
                root: RootType::ResourceHeap,
                table_offset_dwords: 0,
                sgprs: 1,
                base_register: 0,
                user_data: 1,
                slot: 1,
            },
        ],
        used: Vec::new(),
        io: StageIo::Cs(ComputeIo {
            rsrc2: 2 << 1,
            threads: [1, 1, 1],
        }),
        code: dyn_words.iter().flat_map(|w| w.to_le_bytes()).collect(),
    };
        dyn_prog
    };
    let simple = {
    let simple_words = [
        s_mov_b32(1, 0x80),
        0xF408_0100,
        0xFA00_0000,
        0x7E02_0281,
        0xE070_0000,
        0x8001_0100,
        S_ENDPGM,
    ];
    let simple_prog = NativeProgram {
        stage: HwStage::Cs,
        wave64: false,
        vgprs: 4,
        layout: vec![RootParam {
            root: RootType::Table,
            table_offset_dwords: 0,
            sgprs: 1,
            base_register: 0,
            user_data: 0,
            slot: 0,
        }],
        used: vec![UsedResource {
            kind: ResourceType::Uav,
            root: RootType::Table,
            table_offset_dwords: 0,
            lower_bound: 0,
            stride: 0,
            dwords: 4,
            user_data: 0,
            slot: 0,
        }],
        io: StageIo::Cs(ComputeIo {
            rsrc2: 1 << 1,
            threads: [1, 1, 1],
        }),
        code: simple_words.iter().flat_map(|w| w.to_le_bytes()).collect(),
    };
        simple_prog
    };
    vec![
        ("table", table),
        ("narrow", narrow),
        ("root", root),
        ("global", global),
        ("tight", tight),
        ("heap", heap),
        ("simple", simple),
    ]
}

/// (name, FNV-1a 64 of the DXIL, its length) from before the port.
const BEFORE: &[(&str, u64, usize)] = &[("table", 0xbb28bbb6c517b0d9, 2040),
    ("narrow", 0xffc54b1e074f2766, 2260),
    ("root", 0xe4499c06df45df77, 1988),
    ("global", 0x1f500120941691ca, 2868),
    ("tight", 0x295429ae933e30d5, 2044),
    ("heap", 0x5492b722bd985230, 2020),
    ("simple", 0x6d1ca0bbcbd394c7, 1932),];

#[test]
fn dxil_with_the_bitmap_off_is_as_before_the_port() {
    let _one = super::valu_tests::ONE_AT_A_TIME.lock().unwrap_or_else(|e| e.into_inner());
    let lowered: Vec<_> = off(|| {
        programs()
            .into_iter()
            .map(|(name, native)| {
                let (dxil, root_uavs) = dxil(&native);
                (name, dxil, root_uavs)
            })
            .collect()
    });
    for (name, dxil, root_uavs) in &lowered {
        eprintln!("(\"{name}\", {:#018x}, {}),", fnv(dxil), dxil.len());
        // No bitmap slot, and nothing else the port adds.
        assert!(!root_uavs.contains(&251), "{name}: SLOT_DIRTY with the bitmap off");
    }
    if BEFORE.is_empty() {
        return;
    }
    assert_eq!(lowered.len(), BEFORE.len());
    for ((name, dxil, _), &(was_name, was, was_len)) in lowered.iter().zip(BEFORE) {
        assert_eq!(*name, was_name);
        assert_eq!((fnv(dxil), dxil.len()), (was, was_len), "{name}: the DXIL differs from before the port");
    }
}

fn off<R>(f: impl FnOnce() -> R) -> R {
    super::lower::dirty::with_dirty_bitmap(false, f)
}
