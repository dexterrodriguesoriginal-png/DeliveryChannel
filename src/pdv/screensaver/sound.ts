import type { Config } from './machine';
export async function play(video: HTMLVideoElement, { sound, volume }: Pick<Config, 'sound' | 'volume'>) {
  video.muted = sound === 'MUTED';
  if (!video.muted) video.volume = volume / 100;
  try {
    await video.play();
  } catch (error) {
    if (video.muted || (error as Error).name !== 'NotAllowedError') throw error;
    video.muted = true;
    await video.play();
  }
}
