import QtQuick
import Quickshell.Widgets
import "../../components/layout"

MenuPage {
    id: page

    property url dashboardUrl: "http://100.105.116.20:8123"
    property bool loaded: false

    contentItem: content
    onActiveChanged: {
        if (active)
            loaded = true;
    }

    ClippingRectangle {
        id: content

        anchors.fill: parent
        implicitHeight: page.tokens.px(760)
        color: page.tokens.background
        radius: page.tokens.windowRadius

        Loader {
            anchors.fill: parent
            active: page.loaded
            onActiveChanged: {
                if (active)
                    setSource("HomeDashboard.qml", {tokens: page.tokens, url: page.dashboardUrl});
            }
        }
    }
}
