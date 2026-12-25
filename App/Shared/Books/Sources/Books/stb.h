/**
 * @file stb.h
 * @brief Brings stb_truetype into the one file that reads fonts.
 *
 * PlutoVG keeps its own copy of the functions private, so they are compiled a second time from the same source.
 * Marked as a system header, because our warnings do not apply to third-party code.
 */
#ifndef STB_H
#define STB_H

#pragma clang system_header
#define STBTT_STATIC
#define STB_TRUETYPE_IMPLEMENTATION
#include <plutovg-stb-truetype.h>

#endif
