#include "Scaler.h"

#include <gst/gst.h>

bool Scaler::gpuAvailable(bool fullChroma) {
    auto test = [](const char* format) {
        if (qEnvironmentVariableIntValue("ISOREC_NO_GPU") != 0) return false;
        GError* err = nullptr;
        const QString desc = QStringLiteral(
            "videotestsrc num-buffers=3 ! video/x-raw,format=I420,width=640,height=360 ! videoconvert ! d3d11upload "
            "! d3d11convert add-borders=true ! video/x-raw(memory:D3D11Memory),format=%1,width=320,height=240 "
            "! d3d11download ! video/x-raw,format=%1 ! fakesink").arg(QLatin1String(format));
        GstElement* p = gst_parse_launch(desc.toUtf8().constData(), &err);
        bool good = false;
        if (p && !err && gst_element_set_state(p, GST_STATE_PLAYING) != GST_STATE_CHANGE_FAILURE) {
            GstBus* bus = gst_element_get_bus(p);
            if (GstMessage* m = gst_bus_timed_pop_filtered(bus, 3 * GST_SECOND, GstMessageType(GST_MESSAGE_EOS | GST_MESSAGE_ERROR))) {
                good = GST_MESSAGE_TYPE(m) == GST_MESSAGE_EOS;
                gst_message_unref(m);
            }
            gst_object_unref(bus);
        }
        g_clear_error(&err);
        if (p) {
            gst_element_set_state(p, GST_STATE_NULL);
            gst_object_unref(p);
        }
        return good;
    };
    if (fullChroma) {
        static const bool ok444 = test("Y410");
        return ok444;
    }
    static const bool ok = test("NV12");
    return ok;
}

// videoconvert przed d3d11upload przepuszcza obraz bez zmian, a konwertuje tylko format, ktorego karta nie przyjmie.
QString Scaler::toSystem(const QString& size, bool full) {
    if (!gpuAvailable(full)) return QStringLiteral("videoconvertscale add-borders=true ! video/x-raw,%1%2").arg(full ? QStringLiteral("format=Y444_10LE,") : QString(), size);
    return QStringLiteral("videoconvert ! d3d11upload ! ") + fromD3D11(size, full);
}

QString Scaler::fromD3D11(const QString& size, bool full) {
    if (!gpuAvailable(full)) return QStringLiteral("d3d11download ! videoconvertscale add-borders=true ! video/x-raw,%1%2").arg(full ? QStringLiteral("format=Y444_10LE,") : QString(), size);
    return QStringLiteral("d3d11convert add-borders=true ! video/x-raw(memory:D3D11Memory),format=%2,%1 "
                          "! d3d11download ! video/x-raw,format=%2,%1").arg(size, full ? QStringLiteral("Y410") : QStringLiteral("NV12"));
}
