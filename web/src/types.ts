export type MiniVenue = { id: string; name: string; category: string };
export type Filters = { gender: string | null; show_gender: boolean; want: string[]; age_min: number; age_max: number; consent: boolean };
export type Details = { verified?: boolean; status: string | null; gender: string | null; job: string | null; intent: string | null; interests: string[]; common: string[]; prompts: { q: string; a: string }[]; venues: MiniVenue[];
  since: string; stats: { checkins: number; rated: number } | null };
export type Profile = { name: string; birth_date: string; age: number; bio: string; photos: string[] } & Details;
export type Checkin = { id: string; kind: 'venue' | 'neighborhood'; venue_id: string | null; name: string; expires_at: string };
export type Me = {
  id: string; profile: Profile | null; banned?: boolean; moderator?: boolean; reviewer?: boolean; hide_checkins?: boolean; visibility?: 'open' | 'liked_only' | 'paused'; notices?: Notice[]; min_app?: number; ban?: { at: string; reason: string | null; appeal: { at: string; open: boolean; answer: string | null } | null } | null; verify?: { open: boolean; status: null | 'pending' | 'approved' | 'rejected' | 'stale' }; filters?: Filters; checkin?: Checkin | null;
};
export type Place = { in_city: boolean; city: string | null; neighborhood: string | null; district: string | null };
export type Venue = {
  id: string; name: string; category: string; neighborhood: string | null; distance_m: number; here: boolean; saved: boolean; lat: number; lon: number;
  rating: number | null; rating_count: number; active_count: number;
};
export type VenueCheckin = { id: string; user_id: string; name: string; rating: number | null; comment: string | null; active: boolean; days_ago: number };
export type Hood = { name: string; district: string | null; now: number; week: number; venues: Venue[] };
export type MyReport = { id: number; kind: string; reason: string; at: string; result: 'open' | 'none' | 'acted' };
export type Notice = { id: number; kind: string; reason: string; note?: string | null; at: string };
export type Appeal = { id: number; ban: boolean; name: string; body: string; at: string; kind: string | null; reason: string | null; details: string | null; evidence: any };
export type OwnerStats = Record<'people' | 'new7' | 'day' | 'week' | 'checkins7' | 'matches7' | 'messages7' | 'reports' | 'verifications' | 'appeals', number> & { oldest: string | null; wishes: { plate: number; count: number }[];
  feedback: { id: number; kind: 'sorun' | 'oneri'; body: string; device: string | null; at: string; name: string }[]; errors: { text: string; device: string | null; n: number; at: string }[] };
export type VenueDetail = Venue & { here_now: boolean; hours?: number[] | null; photos: { id: number; path: string; user_id: string }[]; checkins: VenueCheckin[] };
export type Card = { id: string; name: string; age: number; bio: string; photos: string[]; proximity: string; close: boolean;
  job: string | null; status: string | null; verified?: boolean; interests: string[]; common: string[] };
export type Match = {
  id: string; user_id: string; name: string; age: number; bio: string; photos: string[]; created_at: string; unread: number;
  last: { body: string; mine: boolean; at: string } | null; my_turn: boolean; news: boolean;
};
export type Meetup = { venue_id: string; venue: string; category: string; neighborhood: string | null; lat: number; lon: number; starts_at: string; status: 'open' | 'accepted' | 'declined' | 'cancelled' };
export type Message = { id: number; rev: number; mine: boolean; kind: 'text' | 'meetup' | 'question'; body: string; at: string; gone: boolean; my_reaction: string | null; their_reaction: string | null; meetup: Meetup | null; question: { mine: string | null; theirs: string | null; answered: boolean } | null };
export type CityMessage = { id: number; user_id: string; name: string; age: number; photo: string | null; mine: boolean; body: string; at: string;
  mentions: { id: string; name: string }[]; to_me: boolean };
export type CheckinLog = { id: string; venue_id: string | null; name: string; category: string | null; city: string; rating: number | null; comment: string | null; at: string; active: boolean; photos: string[] };
export type Stats = Record<'checkins' | 'venues' | 'hoods' | 'categories' | 'rated' | 'photos' | 'mornings' | 'nights' | 'regular', number>;
export type CityStatus = { last: { name: string; body: string; mine: boolean } | null; unread: number; mentions: number };
export type Person = { id: string; name: string; age: number; bio: string; photos: string[]; proximity: string | null; close: boolean;
  me: boolean; match_id: string | null; liked: boolean; can_like: boolean | null } & Details;
export type Report = {
  id: number; kind: string; reason: string; details: string | null; evidence: any; target_user: string | null; target_name: string | null; at: string; same_target: number;
};
export type Fix = { p_lat: number; p_lon: number; p_accuracy: number; p_mocked: boolean };

export interface Backend {
  demo: boolean;
  signedIn(): boolean;
  signUp(email: string, password: string): Promise<'in' | 'code'>;
  signIn(email: string, password: string): Promise<void>;
  verify(type: 'signup' | 'recovery', email: string, code: string): Promise<void>;
  resend(email: string): Promise<void>;
  recover(email: string): Promise<void>;
  setPassword(password: string): Promise<void>;
  signOut(): Promise<void>; signOutOthers(): Promise<void>;
  /** Uygulama kapalıyken bildirim: telefona verilecek, yalnızca bu işe yarayan anahtar. */
  noticeOn(): Promise<{ url: string; key: string; token: string }>; noticeOff(): Promise<void>;
  rpc<T = any>(fn: string, args?: Record<string, unknown>): Promise<T>;
  upload(userId: string, file: Blob, small?: Blob): Promise<string>;
  removeFiles(paths: string[]): Promise<void>;
  /** Onay çekimi: herkese kapalı depoda durur. */
  uploadSelfie(userId: string, file: Blob): Promise<string>; selfieUrl(path: string): Promise<string>; removeSelfies(paths: string[]): Promise<void>;
  /** small: listeler için küçük sürüm. */
  photoUrl(path: string, small?: boolean): string;
}
