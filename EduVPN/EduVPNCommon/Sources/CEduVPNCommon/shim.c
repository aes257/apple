#include "shim.h"

extern const char* RegisterShim(const char* name, const char* version, const char* configDirectory, StateCB cb, int debug) {
	return Register((char *) name, (char *) version, (char *) configDirectory, cb, debug);
}
