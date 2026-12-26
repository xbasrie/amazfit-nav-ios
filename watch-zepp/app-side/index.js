import { BaseSideService } from '@zeppos/zml/base-side'

const NAV_URL = 'http://127.0.0.1:8765/nav'

AppSideService(
  BaseSideService({
    onInit() {},
    onRun() {},
    onDestroy() {},

    onRequest(req, res) {
      if (!req || req.method !== 'GET_NAV') {
        res(null, { ok: false, error: 'Unknown method' })
        return
      }
      this.fetchNav(res)
    },

    async fetchNav(res) {
      try {
        const response = await fetch({ url: NAV_URL, method: 'GET' })
        if (response.status && response.status >= 400) {
          res(null, { ok: false, error: 'HTTP ' + response.status })
          return
        }
        let body = null
        if (typeof response.body === 'string') {
          body = JSON.parse(response.body)
        } else if (response.body && typeof response.body === 'object') {
          body = response.body
        }
        if (!body) {
          res(null, { ok: false, error: 'Respons HP kosong' })
          return
        }
        res(null, { ok: true, data: body })
      } catch (err) {
        const msg = err && err.message ? err.message : String(err)
        res(null, { ok: false, error: 'HP: ' + msg.slice(0, 26) })
      }
    }
  })
)
