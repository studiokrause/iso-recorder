#pragma once
#include <QString>

// Klatkaz kanalu jako liczba calkowita: 24, 25, 30, 50, 60 albo wartosc ulamkowa zapisana x1000
// (23976, 29970, 59940 = 24000/1001, 30000/1001, 60000/1001). Dzieki temu listy kanalow i ustawienia zostaja bez zmian.
namespace FrameRate {
constexpr int kChoices[] = {23976, 24, 25, 29970, 30, 50, 59940, 60};

inline bool fractional(int code) { return code >= 1000; }
inline int nominal(int code) { return fractional(code) ? (code + 500) / 1000 : code; }     // 24 / 30 / 60: GOP, timecode
inline int num(int code) { return fractional(code) ? nominal(code) * 1000 : code; }
inline int den(int code) { return fractional(code) ? 1001 : 1; }
inline double value(int code) { return double(num(code)) / den(code); }
inline QString caps(int code) { return QStringLiteral("%1/%2").arg(num(code)).arg(den(code)); }
inline QString label(int code) {
    return fractional(code) ? QString::number(value(code), 'f', code == 23976 ? 3 : 2) : QString::number(code);
}
// Wartosc z pliku lub ustawien: ulamkowe tylko z listy, calkowite w granicach 1..120.
inline int clamp(int code) {
    if (code == 23976 || code == 29970 || code == 59940) return code;
    return code < 1 ? 1 : code > 120 ? 120 : code;
}
}  // namespace FrameRate
