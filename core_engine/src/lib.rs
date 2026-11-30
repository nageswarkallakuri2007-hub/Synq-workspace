pub mod api;
pub use api::{trackpad_motion, trackpad_click, start_trackpad_listener, stop_trackpad_listener, simulate_trackpad_move, simulate_trackpad_click};
mod frb_generated;