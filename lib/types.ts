export type EventRow = { id:string; title:string; type:string; description:string; image_url:string|null; duration:number; category:string };
export type VenueRow = { id:string; name:string; location:string; has_seat_map:boolean };
export type ShowRow = { id:string; event_id:string; venue_id:string; starts_at:string; price:number; venues:VenueRow };
export type SeatRow = { id:string; show_id:string; row:string; number:number; category:string; price:number; status:'available'|'held'|'booked' };
