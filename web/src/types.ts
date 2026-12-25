export type MiniVenue = { id: string; name: string; category: string };
export type Filters = { gender: string | null; show_gender: boolean; want: string[]; age_min: number; age_max: number; consent: boolean };
export type Details = { gender: string | null; job: string | null; intent: string | null; interests: string[]; common: string[]; prompts: { q: string; a: string }[]; venues: MiniVenue[];
  since: string; stats: { checkins: number; rated: number } | null };
export type Profile = { name: string; birth_date: string; age: number; bio: string; photos: string[] } & Details;
export type Checkin = { id: string; kind: 'venue' | 'neighborhood'; venue_id: string | null; name: string; expires_at: string };
export type Me = {
  id: string; profile: Profile | null; banned?: boolean; moderator?: boolean; reviewer?: boolean; hide_checkins?: boolean; filters?: Filters; checkin?: Checkin | null;
};
export type Place = { in_city: boolean; city: string | null; neighborhood: string | null; district: string | null };
export type Venue = {
  id: string; name: string; category: string; neighborhood: string | null; distance_m: number; here: boolean;
  rating: number | null; rating_count: number; active_count: number;
};
export type VenueCheckin = { id: string; user_id: string; name: string; rating: number | null; comment: string | null; active: boolean; days_ago: number };
export type VenueDetail = Venue & { here_now: boolean; photos: { id: number; path: string; user_id: string }[]; checkins: VenueCheckin[] };
export type Card = { id: string; name: string; age: number; bio: string; photos: string[]; proximity: string; close: boolean;
  job: string | null; interests: string[]; common: string[] };
export type Match = {
  id: string; user_id: string; name: string; age: number; bio: string; photos: string[]; created_at: string; unread: number;
  last: { body: string; mine: boolean; at: string } | null;
};
export type Message = { id: number; mine: boolean; body: string; at: string };
export type CityMessage = { id: number; user_id: string; name: string; age: number; photo: string | null; mine: boolean; body: string; at: string;
  mentions: { id: string; name: string }[]; to_me: boolean };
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
  signOut(): Promise<void>;
  rpc<T = any>(fn: string, args?: Record<string, unknown>): Promise<T>;
  upload(userId: string, file: Blob): Promise<string>;
  removeFiles(paths: string[]): Promise<void>;
  photoUrl(path: string): string;
}
