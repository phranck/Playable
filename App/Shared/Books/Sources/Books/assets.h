/**
 * @file assets.h
 * @brief The loaded fonts, textures and the current cover.
 */
#ifndef ASSETS_H
#define ASSETS_H

#include "draw.h"

/** A loaded font. */
const font *book_asset_font(book_asset asset);
/** A loaded texture. */
const picture *book_asset_picture(book_asset asset);
/** The cover of the current book, or NULL. */
const picture *book_cover_picture(void);
/** True when all assets are there and the book has all its strings. */
bool book_is_ready(const book_info *book);

#endif
