/**
 * Lightweight in-memory TTL cache dengan in-flight request deduplication (coalescing).
 *
 * Dirancang untuk single-instance Node.js (PM2 fork mode) agar lonjakan request
 * serentak (mis. 500 sivitas membuka dashboard/grafik bersamaan) hanya menyentuh
 * MongoDB satu kali per TTL, sementara sisanya dijawab langsung dari RAM.
 */

const DEFAULT_MAX_ENTRIES = 500;
const CLEANUP_INTERVAL_MS = 60 * 1000;

class MemoryCache {
  constructor({ maxEntries = DEFAULT_MAX_ENTRIES } = {}) {
    this._maxEntries = maxEntries;
    this._store = new Map(); // key -> { value, expiresAt }
    this._inFlight = new Map(); // key -> Promise

    this._cleanupTimer = setInterval(() => this._purgeExpired(), CLEANUP_INTERVAL_MS);
    if (typeof this._cleanupTimer.unref === 'function') {
      this._cleanupTimer.unref();
    }
  }

  get(key) {
    const entry = this._store.get(key);
    if (!entry) return undefined;

    if (Date.now() >= entry.expiresAt) {
      this._store.delete(key);
      return undefined;
    }

    return entry.value;
  }

  set(key, value, ttlMs) {
    if (!Number.isFinite(ttlMs) || ttlMs <= 0) return value;

    // Jika penuh dan key baru, buang entri tertua agar pemakaian RAM tetap terkendali
    if (!this._store.has(key) && this._store.size >= this._maxEntries) {
      this._purgeExpired();
      if (this._store.size >= this._maxEntries) {
        const oldestKey = this._store.keys().next().value;
        if (oldestKey !== undefined) {
          this._store.delete(oldestKey);
        }
      }
    }

    this._store.set(key, {
      value,
      expiresAt: Date.now() + ttlMs,
    });
    return value;
  }

  /**
   * Ambil dari cache jika masih segar; jika belum ada, jalankan `loader` sekali saja
   * untuk seluruh pemanggil konkuren pada `key` yang sama.
   */
  async getOrSet(key, ttlMs, loader) {
    const cached = this.get(key);
    if (cached !== undefined) {
      return cached;
    }

    const existingPromise = this._inFlight.get(key);
    if (existingPromise) {
      return existingPromise;
    }

    const promise = Promise.resolve()
      .then(() => loader())
      .then((value) => {
        // Hanya simpan ke cache jika key belum di-invalidate saat loader berjalan
        if (this._inFlight.get(key) === promise) {
          this.set(key, value, ttlMs);
        }
        return value;
      })
      .finally(() => {
        if (this._inFlight.get(key) === promise) {
          this._inFlight.delete(key);
        }
      });

    this._inFlight.set(key, promise);
    return promise;
  }

  invalidate(key) {
    this._store.delete(key);
    this._inFlight.delete(key);
  }

  invalidatePrefix(prefix) {
    for (const key of this._store.keys()) {
      if (key.startsWith(prefix)) {
        this._store.delete(key);
      }
    }
    for (const key of this._inFlight.keys()) {
      if (key.startsWith(prefix)) {
        this._inFlight.delete(key);
      }
    }
  }

  clear() {
    this._store.clear();
    this._inFlight.clear();
  }

  size() {
    return this._store.size;
  }

  _purgeExpired() {
    const now = Date.now();
    for (const [key, entry] of this._store.entries()) {
      if (now >= entry.expiresAt) {
        this._store.delete(key);
      }
    }
  }
}

module.exports = new MemoryCache();
module.exports.MemoryCache = MemoryCache;