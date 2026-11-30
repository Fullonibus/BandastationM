/** Charted navigation regions use virtual coordinates in either environment. */
/datum/overmap/zone
	/// Crew-facing name of the destination or sensed source.
	var/name
	/// Encounter category used by the environment adapter.
	var/kind
	/// Virtual easting; physical turf coordinates are independent.
	var/sector_x
	/// Virtual northing; physical turf coordinates are independent.
	var/sector_y
	/// Circular encounter extent in virtual sector units.
	var/radius
	/// Encounter travel bearing, degrees clockwise from north.
	var/direction = 0

/datum/overmap/zone/New(label, category, cx, cy, size)
	name = label
	kind = category
	sector_x = cx
	sector_y = cy
	radius = size

/** Include the swept segment so fast passage cannot skip a small region. */
/datum/overmap/zone/proc/crosses(ax, ay, bx, by)
	return (bx - sector_x) ** 2 + (by - sector_y) ** 2 <= radius ** 2 || !isnull(overmap_circle_hit(ax, ay, bx - ax, by - ay, sector_x, sector_y, radius))
