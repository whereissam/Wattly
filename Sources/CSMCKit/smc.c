#include "smc.h"
#include <string.h>
#include <IOKit/IOKitLib.h>

// Convert a 4-char string to a uint32 (big-endian FourCC)
static uint32_t fourcc_to_uint32(const char *s) {
    return ((uint32_t)s[0] << 24) |
           ((uint32_t)s[1] << 16) |
           ((uint32_t)s[2] << 8)  |
           ((uint32_t)s[3]);
}

// Convert a uint32 FourCC back to a 4-char string
static void uint32_to_fourcc(uint32_t val, char *out) {
    out[0] = (char)(val >> 24);
    out[1] = (char)(val >> 16);
    out[2] = (char)(val >> 8);
    out[3] = (char)(val);
    out[4] = '\0';
}

// Raw SMC call via IOConnectCallStructMethod
static kern_return_t smc_call(io_connect_t conn, uint32_t selector,
                               SMCParamStruct_t *input, SMCParamStruct_t *output) {
    size_t outputSize = sizeof(SMCParamStruct_t);
    return IOConnectCallStructMethod(conn, 2, // kSMCHandleYPCEvent
                                     input, sizeof(SMCParamStruct_t),
                                     output, &outputSize);
}

kern_return_t smc_open(io_connect_t *conn) {
    io_service_t service = IOServiceGetMatchingService(
        kIOMainPortDefault,
        IOServiceMatching("AppleSMC")
    );
    if (service == IO_OBJECT_NULL) {
        return kIOReturnNotFound;
    }

    kern_return_t result = IOServiceOpen(service, mach_task_self(), 0, conn);
    IOObjectRelease(service);
    return result;
}

kern_return_t smc_close(io_connect_t conn) {
    return IOServiceClose(conn);
}

// Internal: get key info (data type + size) for a given key
static kern_return_t smc_get_key_info(io_connect_t conn, uint32_t key,
                                       SMCKeyInfoData_t *info) {
    SMCParamStruct_t input = {0};
    SMCParamStruct_t output = {0};

    input.key = key;
    input.data8 = SMC_CMD_READ_KEYINFO;

    kern_return_t result = smc_call(conn, 2, &input, &output);
    if (result != kIOReturnSuccess) return result;
    if (output.result != 0) return kIOReturnInternalError;

    *info = output.keyInfo;
    return kIOReturnSuccess;
}

kern_return_t smc_read_key(io_connect_t conn, const char *key, SMCVal_t *val) {
    memset(val, 0, sizeof(SMCVal_t));
    strncpy(val->key, key, SMC_KEY_SIZE);
    val->key[SMC_KEY_SIZE] = '\0';

    uint32_t keyUint = fourcc_to_uint32(key);

    // First get key info to learn data type and size
    SMCKeyInfoData_t info = {0};
    kern_return_t result = smc_get_key_info(conn, keyUint, &info);
    if (result != kIOReturnSuccess) return result;

    // Validate dataSize before any copy
    if (info.dataSize > SMC_MAX_DATA_SIZE) return kIOReturnInternalError;

    val->dataSize = info.dataSize;
    uint32_to_fourcc(info.dataType, val->dataType);

    // Now read the actual bytes
    SMCParamStruct_t input = {0};
    SMCParamStruct_t output = {0};

    input.key = keyUint;
    input.keyInfo.dataSize = info.dataSize;
    input.data8 = SMC_CMD_READ_BYTES;

    result = smc_call(conn, 2, &input, &output);
    if (result != kIOReturnSuccess) return result;
    if (output.result != 0) return kIOReturnInternalError;

    memcpy(val->bytes, output.bytes, info.dataSize);
    return kIOReturnSuccess;
}

kern_return_t smc_write_key(io_connect_t conn, const char *key, SMCVal_t *val) {
    uint32_t keyUint = fourcc_to_uint32(key);

    // Get key info to validate
    SMCKeyInfoData_t info = {0};
    kern_return_t result = smc_get_key_info(conn, keyUint, &info);
    if (result != kIOReturnSuccess) return result;

    // Validate dataSize before any copy
    if (info.dataSize > SMC_MAX_DATA_SIZE) return kIOReturnInternalError;

    SMCParamStruct_t input = {0};
    SMCParamStruct_t output = {0};

    input.key = keyUint;
    input.keyInfo.dataSize = info.dataSize;
    input.data8 = SMC_CMD_WRITE_BYTES;
    memcpy(input.bytes, val->bytes, info.dataSize);

    result = smc_call(conn, 2, &input, &output);
    if (result != kIOReturnSuccess) return result;
    if (output.result != 0) return kIOReturnInternalError;

    return kIOReturnSuccess;
}

kern_return_t smc_get_key_count(io_connect_t conn, uint32_t *count) {
    SMCVal_t val;
    kern_return_t result = smc_read_key(conn, "#KEY", &val);
    if (result != kIOReturnSuccess) return result;

    *count = ((uint32_t)val.bytes[0] << 24) |
             ((uint32_t)val.bytes[1] << 16) |
             ((uint32_t)val.bytes[2] << 8)  |
             ((uint32_t)val.bytes[3]);
    return kIOReturnSuccess;
}

kern_return_t smc_get_key_at_index(io_connect_t conn, uint32_t index, char *key) {
    SMCParamStruct_t input = {0};
    SMCParamStruct_t output = {0};

    input.data8 = SMC_CMD_READ_INDEX;
    input.data32 = index;

    kern_return_t result = smc_call(conn, 2, &input, &output);
    if (result != kIOReturnSuccess) return result;
    if (output.result != 0) return kIOReturnInternalError;

    uint32_to_fourcc(output.key, key);
    return kIOReturnSuccess;
}

int smc_read_ui8(io_connect_t conn, const char *key) {
    SMCVal_t val;
    kern_return_t result = smc_read_key(conn, key, &val);
    if (result != kIOReturnSuccess) return -1;
    if (val.dataSize < 1) return -1;
    return (int)val.bytes[0];
}
