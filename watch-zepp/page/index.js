import { BasePage } from '@zeppos/zml/base-page'
import { createWidget, widget, align, prop } from '@zos/ui'
import { getDeviceInfo } from '@zos/device'
import { setPageBrightTime, pauseDropWristScreenOff } from '@zos/display'
import { Vibrator } from '@zos/sensor'

let SCREEN_W = 390
let SCREEN_H = 450
try {
  const info = getDeviceInfo()
  if (info && info.width > 0) SCREEN_W = info.width
  if (info && info.height > 0) SCREEN_H = info.height
} catch (e) {}

const GREEN = 0x00ff88
const CYAN = 0x00e5ff
const YELLOW = 0xffc107
const WHITE = 0xffffff
const GRAY = 0x9aa7b4
const BG = 0x0d1520
const RED = 0xff3b30

function formatDistance(meters) {
  if (meters === null || meters === undefined || isNaN(meters)) return '--'
  if (meters >= 1000) return (meters / 1000).toFixed(1) + ' km'
  return Math.round(meters) + ' m'
}

function formatEta(seconds) {
  if (!seconds || isNaN(seconds) || seconds <= 0) return '--'
  const mins = Math.max(1, Math.round(seconds / 60))
  if (mins >= 60) return Math.floor(mins / 60) + 'j ' + (mins % 60) + 'm'
  return mins + ' mnt'
}

// Panah besar di canvas 220x220, koordinat 0..220
function drawArrow(canvas, maneuver) {
  if (!canvas) return
  const S = 220
  canvas.clear({ x: 0, y: 0, w: S, h: S })
  const lw = 26
  const line = (x1, y1, x2, y2, color) => {
    canvas.setPaint({ color: color || GREEN, line_width: lw })
    canvas.drawLine({ x1, y1, x2, y2, color: color || GREEN })
  }
  const head = (x, y, dx, dy, color) => {
    // dx,dy arah panah (satuan), sayap tegak lurus
    const px = -dy
    const py = dx
    line(x, y, x - dx * 52 + px * 40, y - dy * 52 + py * 40, color)
    line(x, y, x - dx * 52 - px * 40, y - dy * 52 - py * 40, color)
  }

  switch (maneuver) {
    case 'idle':
      canvas.drawCircle({ center_x: 110, center_y: 110, radius: 34, color: CYAN })
      return
    case 'arrive':
      line(70, 40, 70, 190, YELLOW)
      canvas.drawRect({ x1: 82, y1: 40, x2: 180, y2: 105, color: GREEN })
      return
    case 'turn-left':
      line(150, 195, 150, 95)
      line(150, 95, 45, 95)
      head(45, 95, -1, 0)
      return
    case 'turn-right':
      line(70, 195, 70, 95)
      line(70, 95, 175, 95)
      head(175, 95, 1, 0)
      return
    case 'slight-left':
      line(145, 195, 145, 130)
      line(145, 130, 55, 45)
      head(55, 45, -0.72, -0.69)
      return
    case 'slight-right':
      line(75, 195, 75, 130)
      line(75, 130, 165, 45)
      head(165, 45, 0.72, -0.69)
      return
    case 'sharp-left':
      line(150, 195, 150, 60)
      line(150, 60, 55, 155)
      head(55, 155, -0.71, 0.71)
      return
    case 'sharp-right':
      line(70, 195, 70, 60)
      line(70, 60, 165, 155)
      head(165, 155, 0.71, 0.71)
      return
    case 'uturn':
      line(155, 195, 155, 65)
      line(155, 65, 65, 65)
      line(65, 65, 65, 170)
      head(65, 175, 0, 1)
      return
    case 'roundabout':
      canvas.setPaint({ color: GREEN, line_width: 22 })
      canvas.strokeCircle({ center_x: 110, center_y: 105, radius: 52, color: GREEN })
      line(110, 157, 110, 205)
      line(110, 53, 110, 22)
      head(110, 18, 0, -1)
      return
    default: // straight
      line(110, 200, 110, 45)
      head(110, 38, 0, -1)
  }
}

Page(
  BasePage({
    state: {
      pollTimer: null,
      destroyed: false,
      vibrator: null,
      lastManeuver: '',
      lastAlertKey: '',
      lastSpeedLimit: -1,
      widgets: {}
    },

    onInit() {
      this.state.destroyed = false
      this.keepAwake()
      try {
        this.state.vibrator = new Vibrator()
      } catch (e) {}
    },

    keepAwake() {
      try {
        setPageBrightTime({ brightTime: 60000 })
        pauseDropWristScreenOff({ duration: 60000 })
      } catch (e) {}
    },

    build() {
      const w = this.state.widgets
      createWidget(widget.FILL_RECT, { x: 0, y: 0, w: SCREEN_W, h: SCREEN_H, color: BG })

      // Jarak ke belokan (paling atas, besar)
      w.distTurn = createWidget(widget.TEXT, {
        x: 0, y: 18, w: SCREEN_W, h: 64,
        text_size: 52, color: WHITE,
        align_h: align.CENTER_H, align_v: align.CENTER_V,
        text: '--'
      })

      // Panah arah besar di tengah
      w.arrow = createWidget(widget.CANVAS, {
        x: Math.round((SCREEN_W - 220) / 2), y: 88, w: 220, h: 220
      })
      drawArrow(w.arrow, 'idle')
      this.state.lastManeuver = 'idle'

      // Nama jalan tujuan belokan
      w.street = createWidget(widget.TEXT, {
        x: 16, y: 316, w: SCREEN_W - 32, h: 56,
        text_size: 26, color: CYAN,
        align_h: align.CENTER_H, align_v: align.CENTER_V,
        text: 'Menghubungkan...'
      })

      // Rambu batas kecepatan (kiri bawah panah)
      w.signCanvas = createWidget(widget.CANVAS, { x: 10, y: 250, w: 62, h: 62 })
      w.signText = createWidget(widget.TEXT, {
        x: 10, y: 250, w: 62, h: 62,
        text_size: 26, color: 0x111111,
        align_h: align.CENTER_H, align_v: align.CENTER_V,
        text: ''
      })

      // Footer: ETA | sisa jarak | kecepatan
      const colW = Math.floor(SCREEN_W / 3)
      w.eta = createWidget(widget.TEXT, {
        x: 0, y: 382, w: colW, h: 34, text_size: 28, color: CYAN,
        align_h: align.CENTER_H, align_v: align.CENTER_V, text: '--'
      })
      w.totalDist = createWidget(widget.TEXT, {
        x: colW, y: 382, w: colW, h: 34, text_size: 28, color: WHITE,
        align_h: align.CENTER_H, align_v: align.CENTER_V, text: '--'
      })
      w.speed = createWidget(widget.TEXT, {
        x: colW * 2, y: 382, w: colW, h: 34, text_size: 28, color: YELLOW,
        align_h: align.CENTER_H, align_v: align.CENTER_V, text: '0 km/j'
      })
      w.status = createWidget(widget.TEXT, {
        x: 0, y: 418, w: SCREEN_W, h: 26, text_size: 20, color: GRAY,
        align_h: align.CENTER_H, align_v: align.CENTER_V,
        text: 'Buka app di HP'
      })

      this.schedulePoll(300)
    },

    schedulePoll(delay) {
      if (this.state.destroyed) return
      if (this.state.pollTimer) clearTimeout(this.state.pollTimer)
      this.state.pollTimer = setTimeout(() => this.fetchNav(), delay)
    },

    fetchNav() {
      if (this.state.destroyed) return
      this.request({ method: 'GET_NAV' }, { timeout: 5000 })
        .then((res) => {
          if (this.state.destroyed) return
          if (res && res.ok && res.data) {
            this.updateUI(res.data)
          } else {
            const msg = res && res.error ? res.error : 'Server HP mati'
            this.state.widgets.status.setProperty(prop.TEXT, msg)
          }
          this.schedulePoll(1000)
        })
        .catch((err) => {
          if (this.state.destroyed) return
          const msg = err && err.message ? err.message : 'BLE timeout'
          this.state.widgets.status.setProperty(prop.TEXT, 'Err: ' + String(msg).slice(0, 24))
          this.schedulePoll(1500)
        })
    },

    drawSpeedSign(limit, overspeed) {
      const w = this.state.widgets
      const key = limit + (overspeed ? '!' : '')
      if (this.state.lastSpeedLimit === key) return
      this.state.lastSpeedLimit = key
      w.signCanvas.clear({ x: 0, y: 0, w: 62, h: 62 })
      if (!limit || limit <= 0) {
        w.signText.setProperty(prop.TEXT, '')
        return
      }
      w.signCanvas.drawCircle({ center_x: 31, center_y: 31, radius: 30, color: RED })
      w.signCanvas.drawCircle({ center_x: 31, center_y: 31, radius: 22, color: WHITE })
      w.signText.setProperty(prop.TEXT, String(limit))
    },

    updateUI(nav) {
      const w = this.state.widgets
      this.drawSpeedSign(nav.speedLimit || 0, !!nav.overspeed)
      w.speed.setProperty(prop.TEXT, (nav.speedKmh || 0) + ' km/j')
      w.speed.setProperty(prop.COLOR, nav.overspeed ? RED : YELLOW)

      if (!nav.active) {
        if (this.state.lastManeuver !== 'idle') {
          this.state.lastManeuver = 'idle'
          drawArrow(w.arrow, 'idle')
        }
        w.distTurn.setProperty(prop.TEXT, 'Siap')
        w.street.setProperty(prop.TEXT, 'Pilih tujuan di HP')
        w.eta.setProperty(prop.TEXT, '--')
        w.totalDist.setProperty(prop.TEXT, '--')
        w.status.setProperty(prop.TEXT, (nav.vehicle || 'Motor') + ' • Terhubung')
        return
      }

      const maneuver = nav.maneuver || 'straight'
      if (maneuver !== this.state.lastManeuver) {
        this.state.lastManeuver = maneuver
        drawArrow(w.arrow, maneuver)
      }
      w.distTurn.setProperty(prop.TEXT, formatDistance(nav.distanceToTurn))
      w.street.setProperty(prop.TEXT, nav.nextStreet || nav.streetName || 'Ikuti rute')
      w.eta.setProperty(prop.TEXT, formatEta(nav.etaSeconds))
      w.totalDist.setProperty(prop.TEXT, formatDistance(nav.totalDistance))
      w.status.setProperty(
        prop.TEXT,
        (nav.vehicle || 'Motor') + (nav.arrivalTime ? ' • Tiba ' + nav.arrivalTime : ' • Terhubung')
      )

      // Getar saat belokan dekat / tiba
      const alertKey = maneuver + '_' + (nav.nextStreet || '')
      if (nav.distanceToTurn <= 60 && maneuver !== 'straight' && this.state.lastAlertKey !== alertKey) {
        this.state.lastAlertKey = alertKey
        try {
          if (this.state.vibrator) this.state.vibrator.start()
        } catch (e) {}
      }
      if (nav.distanceToTurn > 200) this.state.lastAlertKey = ''
    },

    onDestroy() {
      this.state.destroyed = true
      if (this.state.pollTimer) clearTimeout(this.state.pollTimer)
    }
  })
)
