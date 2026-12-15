import type { ScaleReading } from './protocols';
export class Stability {
  private samples: { time: number; grams: number }[] = [];
  private ready = false;
  constructor(
    private count = 3,
    private tolerance = 2,
  ) {}
  push({ grams, stable }: ScaleReading, time = Date.now()) {
    if (!grams || grams < 0 || stable !== null) this.samples = [];
    if (grams && grams > 0 && stable !== false)
      this.samples = [...this.samples, { time, grams }]
        .filter((s) => time - s.time <= 1500)
        .slice(-this.count);
    this.ready =
      stable === true ||
      (this.samples.length === this.count &&
        this.samples.every((s) => Math.abs(s.grams - (grams ?? 0)) <= this.tolerance));
  }
  current(now = Date.now()) {
    const last = this.samples.at(-1);
    return last && now >= last.time && now - last.time <= 2000 && this.ready ? last.grams : null;
  }
}
