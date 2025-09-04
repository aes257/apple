#include "libeduvpn_common.h"

// ServerType is defined here based on
// the declaration in eduvpn-common/types/server/server.go
enum ServerType {
	ServerTypeUnknown = 0,
	ServerTypeInstituteAccess,
	ServerTypeSecureInternet,
	ServerTypeCustom
};


enum FSMState {
	StateDeregistered = 0,
	StateMain,
	StateAddingServer,
	StateOAuthStarted,
	StateGettingConfig,
	StateAskLocation,
	StateAskProfile,
	StateGotConfig,
	StateConnecting,
	StateConnected,
	StateDisconnecting,
	StateDisconnected
};

extern const char* RegisterShim(const char* name, const char* version, const char* configDirectory, StateCB cb);

extern const char* AddServerShim(uintptr_t c, int _type, const char* id);
extern const char* AddServerNonInteractiveShim(uintptr_t c, int _type, const char* id);
extern const char* RemoveServerShim(int _type, const char* id);
extern const char* CookieReplyShim(uintptr_t c, const char* data);
extern struct GetConfig_return GetConfigShim(uintptr_t c, int _type, const char* id, int pTCP, int startup);
extern const char* SetProfileIDShim(const char* data);
extern void FreeStringShim(const char* addr);
extern struct DiscoServers_return DiscoServersShim(uintptr_t c, int cache, const char* search);
extern struct DiscoOrganizations_return DiscoOrganizationsShim(uintptr_t c, int cache, const char* search);
extern const char* SetSecureLocationShim(const char* orgID, const char* cc);
extern struct CalculateGateway_return CalculateGatewayShim(const char* subnet);
