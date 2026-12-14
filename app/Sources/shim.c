#include <lean/lean.h>
#include <stdlib.h>
#include <string.h>
#include "shim.h"

extern void lean_initialize_runtime_module(void);
extern lean_object *initialize_searchlib_SearchLib_Launcher(uint8_t builtin);
// Pure Lean functions (SearchLib/Launcher.lean). The state is owned here.
// Exported functions consume every argument (@& is ignored on @[export] in
// this Lean version; checked in the generated Launcher.c).
extern lean_object *searchlib_new(uint32_t k);
extern lean_object *searchlib_set_index(lean_object *s, lean_object *packed);
extern lean_object *searchlib_type(lean_object *s, lean_object *q);
extern lean_object *searchlib_reset(lean_object *s);
extern lean_object *searchlib_screen(lean_object *s);

static lean_object *state = NULL;
static uint32_t state_k = 8;

void sl_init(void) {
  lean_initialize_runtime_module();
  lean_set_panic_messages(false);
  lean_object *r = initialize_searchlib_SearchLib_Launcher(1);
  lean_set_panic_messages(true);
  lean_io_mark_end_initialization();
  if (lean_io_result_is_error(r)) { lean_io_result_show_error(r); abort(); }
  lean_dec_ref(r);
  state = searchlib_new(state_k);
}

static char *screen(void) {
  lean_inc(state);
  lean_object *s = searchlib_screen(state);
  char *out = strdup(lean_string_cstr(s));
  lean_dec(s);
  return out;
}

char *sl_set_index(const char *packed, uint32_t k) {
  if (k != state_k) { lean_dec(state); state_k = k; state = searchlib_new(k); }
  lean_object *p = lean_mk_string(packed);
  state = searchlib_set_index(state, p);
  return screen();
}
char *sl_type(const char *query) {
  lean_object *q = lean_mk_string(query);
  state = searchlib_type(state, q);
  return screen();
}
char *sl_reset(void) { state = searchlib_reset(state); return screen(); }
