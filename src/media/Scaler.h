#pragma once
#include <QString>

// Skalowanie i konwersja formatu obrazu: na karcie graficznej (Direct3D 11), gdy dziala, inaczej na procesorze.
// Pomiar (i5-8400T, UHD 630, 250 klatek 4K -> 1080p ze zrodla I420): procesor 13,7 s czasu CPU, karta 0,7 s.
namespace Scaler {
bool gpuAvailable(bool fullChroma = false);     // proba mini-pipeline'u, raz; ISOREC_NO_GPU=1 wylacza (porownania i awarie sterownika)
// Fragment opisu pipeline'u od surowego obrazu w pamieci systemowej do podanych caps (z czarnymi pasami).
// Z karta wyjscie jest w NV12 (wymiary parzyste), takim, jakiego chca enkodery sprzetowe.
// fullChroma: 10-bitowe 4:4:4 (Y410, na procesorze Y444_10LE) zamiast NV12 - dla ProRes 4444.
QString toSystem(const QString& sizeFields, bool fullChroma = false);
// To samo dla obrazu, ktory juz jest w pamieci karty (przechwytywanie ekranu i okna).
QString fromD3D11(const QString& sizeFields, bool fullChroma = false);
}  // namespace Scaler
