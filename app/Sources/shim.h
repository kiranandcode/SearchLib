// Plain C face of the verified Lean engine (SearchLib/Launcher.lean).
#pragma once
#include <stdint.h>
void sl_init(void);
// Each returns a malloc'd, newline-separated list of item ids (the screen). Caller frees.
char *sl_set_index(const char *packed, uint32_t k); // lines "id\tlowercased name"
char *sl_type(const char *query);                     // lowercased query
char *sl_reset(void);
