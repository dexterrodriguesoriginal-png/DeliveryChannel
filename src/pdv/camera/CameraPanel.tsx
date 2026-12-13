import { useEffect, useRef, useState } from 'react';
import { startScanner } from './cameraScanner';

type Props = { read: (text: string) => void; close: () => void };

export function CameraPanel({ read, close }: Props) {
  const video = useRef<HTMLVideoElement>(null);
  const [facing, setFacing] = useState<'environment' | 'user'>('environment');
  const [error, setError] = useState('');
  const [feedback, setFeedback] = useState(false);
  useEffect(() => {
    let flash: number | undefined;
    const stop = startScanner(video.current!, facing, text => {
      setFeedback(true);
      window.clearTimeout(flash);
      flash = window.setTimeout(() => setFeedback(false), 800);
      read(text);
    }, setError, close);
    return () => {
      stop();
      window.clearTimeout(flash);
    };
  }, [facing, read, close]);
  return <section aria-label="Leitor de câmera" className="sale-camera">
    {error ? <p role="alert">{error}</p> : <>
      <video muted playsInline ref={video} />
      {feedback && <output>Código lido</output>}
      <button className="tile" onClick={() => setFacing(facing === 'user' ? 'environment' : 'user')}>Alternar câmera</button>
    </>}
    <button className="accent" onClick={close}>Fechar</button>
  </section>;
}
