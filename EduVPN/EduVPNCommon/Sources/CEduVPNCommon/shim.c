#include "shim.h"
#include <time.h>

extern const char* RegisterShim(const char* name, const char* version, const char* configDirectory, StateCB cb) {
	return Register((char *) name, (char *) version, (char *) configDirectory, cb);
}

extern const char* AddServerShim(uintptr_t c, int _type, const char* id) {
	return AddServer(c, _type, (char *) id, 0);
}

extern const char* RemoveServerShim(int _type, const char* id) {
	return RemoveServer(_type, (char *) id);
}

extern const char* AddServerNonInteractiveShim(uintptr_t c, int _type, const char* id) {
	long long currentTime = time(NULL);
	return AddServer(c, _type, (char *) id, &currentTime);
}

extern const char* CookieReplyShim(uintptr_t c, const char* data) {
	return CookieReply(c, (char *) data);
}

extern struct GetConfig_return GetConfigShim(uintptr_t c, int _type, const char* id, int pTCP, int startup) {
	return GetConfig(c, _type, id, pTCP, startup);
}

extern const char* SetProfileIDShim(const char* data) {
    return SetProfileID(data);
}

extern void FreeStringShim(const char* addr) {
	return FreeString((char *) addr);
}

extern struct DiscoServers_return DiscoServersShim(uintptr_t c, int cache, const char* search) {
	return DiscoServers(c, cache, (char *) search);
}

extern struct DiscoOrganizations_return DiscoOrganizationsShim(uintptr_t c, int cache, const char* search) {
	return DiscoOrganizations(c, cache, (char *) search);
}

extern const char* SetSecureLocationShim(const char* orgID, const char* cc) {
	return SetSecureLocation((char *) orgID, (char *) cc);
}

extern struct CalculateGateway_return CalculateGatewayShim(const char* subnet) {
	return CalculateGateway((char *) subnet);
}
