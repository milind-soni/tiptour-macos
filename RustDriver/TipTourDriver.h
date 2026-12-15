#pragma once
#include <stdbool.h>
#include <stdint.h>

bool tiptour_check_target(int32_t pid);
bool tiptour_click(int32_t pid, double horizontal, double vertical, int32_t count, bool right);
bool tiptour_key(int32_t pid, const char *key, uint8_t modifiers);
char *tiptour_windows(void);
char *tiptour_match_dom(const char *expression);
void tiptour_free(char *value);
