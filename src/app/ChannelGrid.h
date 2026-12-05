#pragma once
#include <QList>
#include <QRect>
#include <QScrollArea>

class ChannelManager;
class ChannelTile;
class QLabel;
class QPoint;

// Siatka kafli N x N albo uklad "2+8" (dwa duze na gorze, male po cztery w wierszu pod nimi);
// gdy kanaly sie nie mieszcza, siatka przewija sie w pionie.
class ChannelGrid : public QScrollArea {
    Q_OBJECT
public:
    explicit ChannelGrid(ChannelManager* mgr, QWidget* parent = nullptr);
    static constexpr int TwoPlusEight = 10;     // kod widoku 2+8 (liczba kafli)
    void setColumns(int n);                     // 2, 3, 4 albo TwoPlusEight
    // Szerokosc bloku siatki, przy ktorej cols x cols kafli 16:9 wypelnia wysokosc h z rownymi marginesami.
    static int widthForHeight(int h, int cols);
    static constexpr int Pad = 4;   // margines zewnetrzny = polowa odstepu miedzy kadrami (kafel ma wlasne 4 px)

protected:
    void resizeEvent(QResizeEvent*) override;

private:
    void rebuild();
    void relayout();
    // Zmiana kolejnosci przeciaganiem: polprzezroczysta kopia kafla idzie za kursorem,
    // pomaranczowa kreska pokazuje miejsce wstawienia. Upuszczenie poza siatka anuluje.
    void dragBegin(ChannelTile* tile);
    void dragMove(const QPoint& globalPos);
    void dragEnd(const QPoint& globalPos);
    void dragClear();
    int gapAt(const QPoint& innerPos) const;

    ChannelManager* m_mgr;
    QWidget* m_inner;
    QLabel* m_hint;
    QList<ChannelTile*> m_tiles;
    int m_cols = 4;
    QList<QRect> m_cells;                           // biezacy uklad: miejsce kazdego kafla
    int m_dragFrom = -1;                            // indeks przeciaganego kafla (-1 = brak)
    int m_dragGap = -1;
    QLabel* m_ghost = nullptr;
    QWidget* m_marker = nullptr;
};
