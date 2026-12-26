import { PUBLIC_LEVEL } from '$app/env/public';

/** Which competition this deployment runs. Set per Vercel project with PUBLIC_LEVEL. */
export type Level = 'district' | 'state';

export const LEVEL: Level = PUBLIC_LEVEL === 'state' ? 'state' : 'district';
export const isState = LEVEL === 'state';
export const isDistrict = LEVEL === 'district';
