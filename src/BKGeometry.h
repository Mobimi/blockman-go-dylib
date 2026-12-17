#pragma once

namespace bk {

struct Point {
  double x;
  double y;
};

struct Size {
  double width;
  double height;
};

struct Rect {
  double x;
  double y;
  double width;
  double height;
};

inline Point CenterOf(const Rect &rect) {
  return Point{rect.x + rect.width / 2.0, rect.y + rect.height / 2.0};
}

inline Rect RectCenteredAt(const Point &center, const Size &size) {
  return Rect{center.x - size.width / 2.0, center.y - size.height / 2.0,
              size.width, size.height};
}

inline Rect CenteredRect(const Rect &bounds, const Size &item) {
  return RectCenteredAt(CenterOf(bounds), item);
}

// Keep the whole item inside bounds. If it is larger than bounds, pin the
// top-left so the title bar and first controls remain usable.
inline Rect ClampRect(const Rect &item, const Rect &bounds) {
  double x = item.x;
  double y = item.y;
  if (item.width >= bounds.width) {
    x = bounds.x;
  } else {
    const double maxX = bounds.x + bounds.width - item.width;
    if (x < bounds.x) x = bounds.x;
    if (x > maxX) x = maxX;
  }
  if (item.height >= bounds.height) {
    y = bounds.y;
  } else {
    const double maxY = bounds.y + bounds.height - item.height;
    if (y < bounds.y) y = bounds.y;
    if (y > maxY) y = maxY;
  }
  return Rect{x, y, item.width, item.height};
}

}  // namespace bk
