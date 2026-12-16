// The user whose launchd domain holds the service.
#ifdef _WIN32
int moonlight_uid(void) { return 0; }
#else
#include <unistd.h>
int moonlight_uid(void) { return (int)getuid(); }
#endif
