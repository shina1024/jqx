///|
pub extend Mark with Eq::{equal, not_equal}

///|
pub extend Mark with Hash::{hash, hash_combine}

///|
pub extend Mark with Compare::{lt, le, ge, compare, gt}

///|
pub extend MarkSlotMap with Eq::{equal, not_equal}

///|
pub extend MarkSlotMap with Hash::{hash, hash_combine}

///|
pub extend Slot with Eq::{equal, not_equal}

///|
pub extend Slot with Hash::{hash, hash_combine}

///|
pub extend State with Eq::{equal, not_equal}

///|
pub extend State with Hash::{hash, hash_combine}
