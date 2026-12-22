#pragma once
#include "pack.hpp"
#include "motion.hpp"
#include <cstdint>
#include <string>
#include <vector>

struct Canvas {
    int w = 0, h = 0;
    std::vector<uint8_t> px; // premultiplied BGRA
    void resize(int width, int height);
    void clear();
    void blendPixel(int x, int y, uint8_t r, uint8_t g, uint8_t b, uint8_t a);
    void fillRect(int x, int y, int rw, int rh, uint8_t r, uint8_t g, uint8_t b, uint8_t a);
    void fillRoundRect(double x, double y, double rw, double rh, double radius, uint8_t r, uint8_t g, uint8_t b, uint8_t a);
    void strokeRoundRect(double x, double y, double rw, double rh, double radius, double lw, uint8_t r, uint8_t g, uint8_t b, uint8_t a);
    void fillEllipse(double cx, double cy, double rx, double ry, uint8_t r, uint8_t g, uint8_t b, uint8_t a);
    void blitScaled(const RgbaImage& img, bool flipX, double alpha, bool plusLighter);
    void blitSprite(const RgbaImage& img, bool flipX, double alpha, bool plusLighter, const SpriteXform& xf);
};

void drawContactShadow(Canvas& c, double yFrac, double alpha, double widthScale = 1, double heightScale = 1);
void drawSillGuide(Canvas& c, double yFrac, bool preview);
void drawEmoteBadge(Canvas& c, const std::string& glyph, double age, double duration, double startX, double startY, double driftX, double batteryFrac);
void drawHoverBar(Canvas& c, int hoverIndex, bool passing);
void drawHintPill(Canvas& c, const std::string& text, bool battery, double batteryFrac);
void drawTrayIcon(Canvas& c, int indicator); // 0 none, 1 pass orange, 2 reminder lime, 3 full limeSoft
void drawBatteryIcon(Canvas& c, double fraction);
