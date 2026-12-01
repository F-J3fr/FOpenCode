import QtQuick
import QtQuick.Shapes
import qs.Ui
import qs.Commons

// The FOpenCode logo in the bar, drawn in the bar's own colour so it follows
// the theme. Clicking it opens the app, with the model from the "model"
// setting when one is given.
BarWidget {
  id: root
  moduleName: "fopencode.launcher"

  readonly property string model: String(setting("model", ""))

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  // The model name comes from the user's own shell.json, but it is still
  // quoted so a stray space or quote can't break the command.
  function quoted(value) {
    return "'" + value.replace(/'/g, "'\\''") + "'"
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    tooltipText: "FOpenCode"
    iconComponent: Component {
      Item {
        width: 24
        height: 24
        Shape {
          anchors.fill: parent
          antialiasing: true
          layer.enabled: true
          layer.samples: 4
          ShapePath {
            fillColor: button.foreground
            fillRule: ShapePath.OddEvenFill
            strokeWidth: 0
            strokeColor: "transparent"
            PathSvg {
              path: "M6 3H18A4 4 0 0 1 22 7V14A4 4 0 0 1 18 18H11L6.5 22V18H6A4 4 0 0 1 2 14V7A4 4 0 0 1 6 3Z M6.4 8.3L7.8 6.9L11.4 10.5L7.8 14.1L6.4 12.7L8.6 10.5Z M12.6 12.1H17.6V14.1H12.6Z"
            }
          }
        }
      }
    }
    onPressed: function(b) {
      root.bar.run(root.model ? "fopencode " + root.quoted(root.model) : "fopencode")
    }
  }
}
