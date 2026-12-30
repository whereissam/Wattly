#ifndef SMC_H
#define SMC_H

#include <stdint.h>
#include <IOKit/IOKitLib.h>

// SMC kernel index constants
#define SMC_CMD_READ_BYTES   5
#define SMC_CMD_WRITE_BYTES  6
#define SMC_CMD_READ_KEYINFO 9
#define SMC_CMD_READ_INDEX  8

// SMC data types (FourCC as uint32)
#define SMC_TYPE_UI8  "ui8 "
#define SMC_TYPE_UI16 "ui16"
#define SMC_TYPE_UI32 "ui32"
#define SMC_TYPE_SI8  "si8 "
#define SMC_TYPE_FLAG "flag"
#define SMC_TYPE_FLT  "flt "

#define SMC_KEY_SIZE 4
#define SMC_MAX_DATA_SIZE 32

typedef struct {
    char key[SMC_KEY_SIZE + 1];       // 4-char key + null terminator
    uint32_t dataSize;
    char dataType[SMC_KEY_SIZE + 1];  // 4-char type + null terminator
    uint8_t bytes[SMC_MAX_DATA_SIZE];
} SMCVal_t;

// Structs for IOKit SMC communication. Natural alignment: AppleSMC expects
// sizeof(SMCParamStruct_t) == 80 (packing them made it 74 and every call fail).

typedef struct {
    char major;
    char minor;
    char build;
    char reserved;
    uint16_t release;
} SMCKeyInfoVers_t;

typedef struct {
    uint16_t version;
    uint16_t length;
    uint32_t cpuPLimit;
    uint32_t gpuPLimit;
    uint32_t memPLimit;
} SMCKeyInfoPLimitData_t;

typedef struct {
    uint32_t dataSize;
    uint32_t dataType;
    uint8_t dataAttributes;
} SMCKeyInfoData_t;

typedef struct {
    uint32_t key;
    SMCKeyInfoVers_t vers;
    SMCKeyInfoPLimitData_t pLimitData;
    SMCKeyInfoData_t keyInfo;
    uint8_t result;
    uint8_t status;
    uint8_t data8;
    uint32_t data32;
    uint8_t bytes[SMC_MAX_DATA_SIZE];
} SMCParamStruct_t;

_Static_assert(sizeof(SMCParamStruct_t) == 80, "SMCParamStruct_t must match the AppleSMC ABI");

/// Open a connection to the AppleSMC IOService.
/// Returns kIOReturnSuccess on success. Caller must call smc_close() when done.
kern_return_t smc_open(io_connect_t *conn);

/// Close an SMC connection.
kern_return_t smc_close(io_connect_t conn);

/// Read an SMC key. Populates `val` with the key's data type, size, and raw bytes.
/// Returns kIOReturnSuccess on success.
kern_return_t smc_read_key(io_connect_t conn, const char *key, SMCVal_t *val);

/// Write an SMC key. The caller must set val->key, val->dataSize, and val->bytes.
/// Returns kIOReturnSuccess on success. Requires root privileges.
kern_return_t smc_write_key(io_connect_t conn, const char *key, SMCVal_t *val);

/// Get the total number of SMC keys.
kern_return_t smc_get_key_count(io_connect_t conn, uint32_t *count);

/// Get the key at a given index (0-based).
kern_return_t smc_get_key_at_index(io_connect_t conn, uint32_t index, char *key);

/// Helper: read a single byte (ui8/flag) from an SMC key.
/// Returns -1 on error.
int smc_read_ui8(io_connect_t conn, const char *key);

#endif // SMC_H
