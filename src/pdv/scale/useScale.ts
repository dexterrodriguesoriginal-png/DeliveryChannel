import { useState, useEffect, useRef } from 'react';
import { loadConfig, saveConfig, type Config } from './scaleConfig';
import { SerialScale, connected, disconnected, webSerial } from './serialScale';
import { Stability } from './stability';
import type { ScaleReading } from './protocols';
type Frame = ScaleReading & { time: number };
const empty = { frames: [] as Frame[], good: 0, bad: 0 };
export function useScale(id?: string) {
  const [revision, reload] = useState(0);
  const [status, setStatus] = useState(disconnected);
  const [config, setConfig] = useState(() => loadConfig(id || ''));
  const [log, setLog] = useState(empty);
  const [stable, setStable] = useState<number | null>(null);
  const [expired, setExpired] = useState(true);
  const service = useRef<SerialScale | null>(null);
  const closing = useRef(Promise.resolve());
  const stability = useRef(new Stability());
  useEffect(() => {
    const options = loadConfig(id || '');
    setConfig({ ...options });
    setLog(empty);
    setStatus(disconnected);
    setStable(null);
    setExpired(true);
    stability.current = new Stability();
    if (!id || !options.enabled || !webSerial()) return;
    let active = true;
    let timeout: ReturnType<typeof setTimeout>;
    const serial = new SerialScale(
      options,
      (s) => {
        if (!active) return;
        setStatus(s);
        stability.current = new Stability();
        setStable(null);
        setExpired(true);
        if (s === connected) {
          saveConfig(id, options);
          setConfig({ ...options });
        }
      },
      (reading) => {
        if (!active) return;
        const time = Date.now();
        stability.current.push(reading, time);
        setStable(stability.current.current(time));
        setExpired(false);
        clearTimeout(timeout);
        timeout = setTimeout(() => {
          setStable(null);
          setExpired(true);
        }, 2001);
        setLog((prev) => ({
          frames: [{ ...reading, time }, ...prev.frames.slice(0, 49)],
          good: prev.good + Number(!!reading.grams),
          bad: prev.bad + Number(!reading.grams),
        }));
      },
      webSerial(),
      closing.current,
    );
    service.current = serial;
    void serial.start();
    return () => {
      active = false;
      clearTimeout(timeout);
      service.current = null;
      closing.current = serial.dispose();
    };
  }, [id, revision]);
  return {
    config,
    status,
    log,
    stable,
    grams: expired ? null : log.frames[0]?.grams,
    enabled: !!id && config.enabled,
    live: status === connected,
    current: () => stability.current.current(),
    connect: () => service.current?.connect(),
    save: (next: Config) => {
      if (!id || !saveConfig(id, next)) return false;
      reload((n) => n + 1);
      return true;
    },
  };
}
export type Scale = ReturnType<typeof useScale>;
