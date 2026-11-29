/** Ring muscle cut from beneath a space worm's armor. */
/obj/item/food/meat/slab/space_worm
	name = "space worm meat"
	desc = "Плотный кусок мяса из-под панциря космического глиста. Мышечные волокна свёрнуты кольцами."
	icon = 'modular_bandastation/space_overmap/icons/space_worm_loot.dmi'
	icon_state = "worm_meat"
	tastes = list("жилистого мяса" = 2, "соли" = 1)

/** An intact gland from beside a space worm's mouth, ready for the reagent grinder. */
/obj/item/space_worm_acid_gland
	name = "space worm acid gland"
	desc = "Упругая железа в полупрозрачной оболочке. В измельчителе из неё можно извлечь серную кислоту."
	icon = 'modular_bandastation/space_overmap/icons/space_worm_loot.dmi'
	icon_state = "acid_gland"
	w_class = WEIGHT_CLASS_SMALL

/obj/item/space_worm_acid_gland/grind_results()
	return list(/datum/reagent/toxin/acid = 10)
