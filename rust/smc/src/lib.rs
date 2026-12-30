//! Rust implementation of the CSMCKit SMC interface.
//!
//! Exposes a C-compatible ABI matching smc.h so that Swift (via SPM) can link
//! against this static library instead of the original C implementation.

#![allow(non_camel_case_types)]

use std::ffi::CStr;
use std::os::raw::c_char;
use std::ptr;

// ── IOKit FFI bindings ──────────────────────────────────────────────────────

type kern_return_t = i32;
type io_connect_t = u32;
type io_object_t = u32;
type io_service_t = io_object_t;
type mach_port_t = u32;
type task_port_t = mach_port_t;

const IO_OBJECT_NULL: io_object_t = 0;
const K_IO_RETURN_SUCCESS: kern_return_t = 0;
const K_IO_RETURN_NOT_FOUND: kern_return_t = -536_870_160; // 0xe00002f0
const K_IO_RETURN_INTERNAL_ERROR: kern_return_t = -536_870_199; // 0xe00002c9

extern "C" {
    fn mach_task_self() -> task_port_t;

    fn IOServiceGetMatchingService(
        main_port: mach_port_t,
        matching: *mut core::ffi::c_void,
    ) -> io_service_t;

    fn IOServiceMatching(name: *const c_char) -> *mut core::ffi::c_void;

    fn IOServiceOpen(
        service: io_service_t,
        owning_task: task_port_t,
        connect_type: u32,
        connection: *mut io_connect_t,
    ) -> kern_return_t;

    fn IOServiceClose(connection: io_connect_t) -> kern_return_t;

    fn IOObjectRelease(object: io_object_t) -> kern_return_t;

    fn IOConnectCallStructMethod(
        connection: io_connect_t,
        selector: u32,
        input_struct: *const u8,
        input_struct_cnt: usize,
        output_struct: *mut u8,
        output_struct_cnt: *mut usize,
    ) -> kern_return_t;

    // We need kIOMainPortDefault — it's a global variable (mach_port_t)
    // On modern macOS it's 0 (kIOMainPortDefault = 0)
    // static kIOMainPortDefault: mach_port_t;
}

const K_IO_MAIN_PORT_DEFAULT: mach_port_t = 0;

// ── SMC constants ───────────────────────────────────────────────────────────

const SMC_CMD_READ_BYTES: u8 = 5;
const SMC_CMD_WRITE_BYTES: u8 = 6;
const SMC_CMD_READ_INDEX: u8 = 8;
const SMC_CMD_READ_KEYINFO: u8 = 9;
const SMC_KEY_SIZE: usize = 4;
const SMC_MAX_DATA_SIZE: usize = 32;

// ── Structs matching the AppleSMC kernel ABI ───────────────────────────────
// These must use natural C alignment (sizeof SMCParamStruct == 80). They were
// `packed` (74 bytes), so AppleSMC rejected every call with a size mismatch:
// no key could be read and no charge-control write ever reached the SMC.

#[repr(C)]
#[derive(Clone, Copy)]
struct SMCKeyInfoVers {
    major: u8,
    minor: u8,
    build: u8,
    reserved: u8,
    release: u16,
}

#[repr(C)]
#[derive(Clone, Copy)]
struct SMCKeyInfoPLimitData {
    version: u16,
    length: u16,
    cpu_p_limit: u32,
    gpu_p_limit: u32,
    mem_p_limit: u32,
}

#[repr(C)]
#[derive(Clone, Copy)]
struct SMCKeyInfoData {
    data_size: u32,
    data_type: u32,
    data_attributes: u8,
}

#[repr(C)]
#[derive(Clone, Copy)]
struct SMCParamStruct {
    key: u32,
    vers: SMCKeyInfoVers,
    p_limit_data: SMCKeyInfoPLimitData,
    key_info: SMCKeyInfoData,
    result: u8,
    status: u8,
    data8: u8,
    data32: u32,
    bytes: [u8; SMC_MAX_DATA_SIZE],
}

impl SMCParamStruct {
    fn zeroed() -> Self {
        unsafe { std::mem::zeroed() }
    }
}

/// Public SMCVal_t struct matching smc.h layout exactly.
#[repr(C)]
pub struct SMCVal {
    pub key: [c_char; SMC_KEY_SIZE + 1],
    pub data_size: u32,
    pub data_type: [c_char; SMC_KEY_SIZE + 1],
    pub bytes: [u8; SMC_MAX_DATA_SIZE],
}

// ── Helper functions ────────────────────────────────────────────────────────

/// Convert a 4-char key to a big-endian u32 FourCC.
fn fourcc_to_u32(s: &[u8]) -> u32 {
    (u32::from(s[0]) << 24)
        | (u32::from(s[1]) << 16)
        | (u32::from(s[2]) << 8)
        | u32::from(s[3])
}

/// Convert a u32 FourCC back to a 4-char null-terminated buffer.
fn u32_to_fourcc(val: u32) -> [c_char; 5] {
    [
        (val >> 24) as c_char,
        (val >> 16) as c_char,
        (val >> 8) as c_char,
        val as c_char,
        0,
    ]
}

/// Raw SMC call via IOConnectCallStructMethod.
fn smc_call(conn: io_connect_t, input: &SMCParamStruct, output: &mut SMCParamStruct) -> kern_return_t {
    let mut output_size = std::mem::size_of::<SMCParamStruct>();
    unsafe {
        IOConnectCallStructMethod(
            conn,
            2, // kSMCHandleYPCEvent
            input as *const SMCParamStruct as *const u8,
            std::mem::size_of::<SMCParamStruct>(),
            output as *mut SMCParamStruct as *mut u8,
            &mut output_size,
        )
    }
}

/// Internal: get key info (data type + size) for a given key.
fn get_key_info(conn: io_connect_t, key: u32) -> Result<SMCKeyInfoData, kern_return_t> {
    let mut input = SMCParamStruct::zeroed();
    let mut output = SMCParamStruct::zeroed();

    input.key = key;
    input.data8 = SMC_CMD_READ_KEYINFO;

    let result = smc_call(conn, &input, &mut output);
    if result != K_IO_RETURN_SUCCESS {
        return Err(result);
    }
    // Read the packed result field
    let out_result = { output.result };
    if out_result != 0 {
        return Err(K_IO_RETURN_INTERNAL_ERROR);
    }

    Ok(output.key_info)
}

// ── Public C ABI functions ──────────────────────────────────────────────────

/// Open a connection to the AppleSMC IOService.
#[no_mangle]
pub extern "C" fn smc_open(conn: *mut io_connect_t) -> kern_return_t {
    let service_name = b"AppleSMC\0";
    let service = unsafe {
        IOServiceGetMatchingService(
            K_IO_MAIN_PORT_DEFAULT,
            IOServiceMatching(service_name.as_ptr() as *const c_char),
        )
    };
    if service == IO_OBJECT_NULL {
        return K_IO_RETURN_NOT_FOUND;
    }

    let result = unsafe { IOServiceOpen(service, mach_task_self(), 0, conn) };
    unsafe {
        IOObjectRelease(service);
    }
    result
}

/// Close an SMC connection.
#[no_mangle]
pub extern "C" fn smc_close(conn: io_connect_t) -> kern_return_t {
    unsafe { IOServiceClose(conn) }
}

/// Read an SMC key.
#[no_mangle]
pub extern "C" fn smc_read_key(
    conn: io_connect_t,
    key: *const c_char,
    val: *mut SMCVal,
) -> kern_return_t {
    let val = unsafe { &mut *val };

    // Zero out val
    *val = unsafe { std::mem::zeroed() };

    // Copy key name
    let key_bytes = unsafe { CStr::from_ptr(key).to_bytes() };
    if key_bytes.len() < SMC_KEY_SIZE {
        return K_IO_RETURN_INTERNAL_ERROR;
    }
    for i in 0..SMC_KEY_SIZE {
        val.key[i] = key_bytes[i] as c_char;
    }
    val.key[SMC_KEY_SIZE] = 0;

    let key_u32 = fourcc_to_u32(key_bytes);

    // Get key info
    let info = match get_key_info(conn, key_u32) {
        Ok(info) => info,
        Err(e) => return e,
    };

    let data_size = { info.data_size };
    if data_size as usize > SMC_MAX_DATA_SIZE {
        return K_IO_RETURN_INTERNAL_ERROR;
    }

    val.data_size = data_size;
    let data_type = { info.data_type };
    let type_cc = u32_to_fourcc(data_type);
    val.data_type[..5].copy_from_slice(&type_cc);

    // Read actual bytes
    let mut input = SMCParamStruct::zeroed();
    let mut output = SMCParamStruct::zeroed();

    input.key = key_u32;
    input.key_info.data_size = data_size;
    input.data8 = SMC_CMD_READ_BYTES;

    let result = smc_call(conn, &input, &mut output);
    if result != K_IO_RETURN_SUCCESS {
        return result;
    }
    let out_result = { output.result };
    if out_result != 0 {
        return K_IO_RETURN_INTERNAL_ERROR;
    }

    let out_bytes = { output.bytes };
    val.bytes[..data_size as usize].copy_from_slice(&out_bytes[..data_size as usize]);
    K_IO_RETURN_SUCCESS
}

/// Write an SMC key. Requires root privileges.
#[no_mangle]
pub extern "C" fn smc_write_key(
    conn: io_connect_t,
    key: *const c_char,
    val: *mut SMCVal,
) -> kern_return_t {
    let key_bytes = unsafe { CStr::from_ptr(key).to_bytes() };
    if key_bytes.len() < SMC_KEY_SIZE {
        return K_IO_RETURN_INTERNAL_ERROR;
    }
    let key_u32 = fourcc_to_u32(key_bytes);

    // Get key info to validate
    let info = match get_key_info(conn, key_u32) {
        Ok(info) => info,
        Err(e) => return e,
    };

    let data_size = { info.data_size };
    if data_size as usize > SMC_MAX_DATA_SIZE {
        return K_IO_RETURN_INTERNAL_ERROR;
    }

    let mut input = SMCParamStruct::zeroed();
    let mut output = SMCParamStruct::zeroed();

    input.key = key_u32;
    input.key_info.data_size = data_size;
    input.data8 = SMC_CMD_WRITE_BYTES;

    let val_ref = unsafe { &*val };
    let val_bytes = { val_ref.bytes };
    input.bytes[..data_size as usize].copy_from_slice(&val_bytes[..data_size as usize]);

    let result = smc_call(conn, &input, &mut output);
    if result != K_IO_RETURN_SUCCESS {
        return result;
    }
    let out_result = { output.result };
    if out_result != 0 {
        return K_IO_RETURN_INTERNAL_ERROR;
    }

    K_IO_RETURN_SUCCESS
}

/// Get the total number of SMC keys.
#[no_mangle]
pub extern "C" fn smc_get_key_count(conn: io_connect_t, count: *mut u32) -> kern_return_t {
    let mut val: SMCVal = unsafe { std::mem::zeroed() };
    let key = b"#KEY\0";
    let result = smc_read_key(conn, key.as_ptr() as *const c_char, &mut val);
    if result != K_IO_RETURN_SUCCESS {
        return result;
    }

    unsafe {
        *count = (u32::from(val.bytes[0]) << 24)
            | (u32::from(val.bytes[1]) << 16)
            | (u32::from(val.bytes[2]) << 8)
            | u32::from(val.bytes[3]);
    }
    K_IO_RETURN_SUCCESS
}

/// Get the key at a given index (0-based).
#[no_mangle]
pub extern "C" fn smc_get_key_at_index(
    conn: io_connect_t,
    index: u32,
    key: *mut c_char,
) -> kern_return_t {
    let mut input = SMCParamStruct::zeroed();
    let mut output = SMCParamStruct::zeroed();

    input.data8 = SMC_CMD_READ_INDEX;
    input.data32 = index;

    let result = smc_call(conn, &input, &mut output);
    if result != K_IO_RETURN_SUCCESS {
        return result;
    }
    let out_result = { output.result };
    if out_result != 0 {
        return K_IO_RETURN_INTERNAL_ERROR;
    }

    let out_key = { output.key };
    let fourcc = u32_to_fourcc(out_key);
    unsafe {
        ptr::copy_nonoverlapping(fourcc.as_ptr(), key, 5);
    }
    K_IO_RETURN_SUCCESS
}

/// Helper: read a single byte (ui8/flag) from an SMC key.
/// Returns -1 on error.
#[no_mangle]
pub extern "C" fn smc_read_ui8(conn: io_connect_t, key: *const c_char) -> i32 {
    let mut val: SMCVal = unsafe { std::mem::zeroed() };
    let result = smc_read_key(conn, key, &mut val);
    if result != K_IO_RETURN_SUCCESS {
        return -1;
    }
    if val.data_size < 1 {
        return -1;
    }
    i32::from(val.bytes[0])
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_fourcc_roundtrip() {
        let key = b"BCLM";
        let val = fourcc_to_u32(key);
        let back = u32_to_fourcc(val);
        assert_eq!(back[0] as u8, b'B');
        assert_eq!(back[1] as u8, b'C');
        assert_eq!(back[2] as u8, b'L');
        assert_eq!(back[3] as u8, b'M');
        assert_eq!(back[4], 0);
    }

    #[test]
    fn test_struct_sizes() {
        // AppleSMC's user client expects the naturally aligned 80-byte struct.
        assert_eq!(std::mem::size_of::<SMCKeyInfoVers>(), 6);
        assert_eq!(std::mem::size_of::<SMCKeyInfoPLimitData>(), 16);
        assert_eq!(std::mem::size_of::<SMCKeyInfoData>(), 12);
        assert_eq!(std::mem::size_of::<SMCParamStruct>(), 80);
        assert_eq!(std::mem::offset_of!(SMCParamStruct, key_info), 28);
        assert_eq!(std::mem::offset_of!(SMCParamStruct, result), 40);
        assert_eq!(std::mem::offset_of!(SMCParamStruct, data8), 42);
        assert_eq!(std::mem::offset_of!(SMCParamStruct, data32), 44);
        assert_eq!(std::mem::offset_of!(SMCParamStruct, bytes), 48);
    }
}
