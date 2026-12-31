module MySemisto
  # P.2 — helpers d'affichage de la Pépinière (portail). Aucun libellé en dur (i18n
  # partout) ; les libellés botaniques réutilisent le vocabulaire Planto existant
  # (`planto.values.*`) — jamais de champ inventé.
  module NurseryHelper
    NURSERY_STATUS_COLORS = {
      available:     "#2D6A4F", # En stock — vert
      in_production: "#EF9B0D", # En production — ambre
      sold_out:      "#a89f92"  # Épuisé — gris
    }.freeze

    # ── Panier & commande active (surfaçage) ────────────────────────────────────
    # Compteur du badge de nav SANS créer de panier (lecture seule).
    def nursery_cart_count(member)
      return 0 if member.nil?

      Nursery::Cart.find_by(member_id: member.id)&.plant_count.to_i
    end

    # La commande pépinière active la plus récente du membre (carte accueil + bandeau
    # catalogue). Cross-hub, member-scopé. nil si aucune.
    def active_nursery_order(member)
      return nil if member.nil?

      Nursery::Order.where(member_id: member.id).active.recent.first
    end

    # Message de la région live (aria-live) après un changement de stepper : annonce
    # le CAP au stock si la demande a été rabotée, sinon l'état du panier / le retrait.
    def nursery_cart_live_message(batch, quantity, requested:)
      requested = requested.to_i
      capped = requested > quantity && quantity.positive? && !batch.site&.hides_quantities?
      return t("my_semisto.nursery.catalog.stock_left", count: quantity) if capped
      return t("my_semisto.nursery.catalog.in_cart_aria", count: quantity) if quantity.positive?

      t("my_semisto.nursery.cart.removed")
    end

    # ── Prix (FR : « 12,50 € », « 8 € ») ────────────────────────────────────────
    def nursery_euros(cents)
      return nil if cents.nil?

      euros = cents / 100.0
      str = (euros == euros.to_i) ? euros.to_i.to_s : format("%.2f", euros).sub(".", ",")
      "#{str} €"
    end

    def nursery_from_price(group)
      price = group.min_price_euros
      price && t("my_semisto.nursery.catalog.from_price", price: nursery_euros(group.min_price_cents))
    end

    # Variante COURTE pour le tableau (« dès 12 € ») — la densité du bon de commande
    # (CDO) : moins de mots, plus de débit.
    def nursery_from_price_short(group)
      price = group.min_price_euros
      price && t("my_semisto.nursery.catalog.from_price_short", price: nursery_euros(group.min_price_cents))
    end

    # ── Tableau : type de plante en sous-titre discret (CDO) ────────────────────
    # Réutilise le vocabulaire Planto (Arbre / Arbuste / Vivace…), filet = la
    # catégorie d'usage. Jamais de libellé inventé.
    def nursery_type_label(group)
      planto_value(:plant_type, group.species.plant_type).presence || nursery_category_label(group.category)
    end

    # ── Statut d'un groupe (bandeau carte) ──────────────────────────────────────
    def nursery_status_color(status) = NURSERY_STATUS_COLORS.fetch(status.to_sym, "#a89f92")
    def nursery_status_label(status) = t("my_semisto.nursery.status.#{status}")

    # ── Catégories d'usage ──────────────────────────────────────────────────────
    def nursery_category_label(key) = t("my_semisto.nursery.categories.#{key}")

    # ── Chemins ─────────────────────────────────────────────────────────────────
    def nursery_plant_path_for(group)
      my_semisto_nursery_plant_path(group.species_id, variety_id: group.variety_id)
    end

    # ── Identifiants DOM stables des steppers (catalogue / fiche / MODALE) ───────
    # `scope` distingue la MÊME référence de lot rendue à deux endroits en même
    # temps (ligne du tableau ET modale de détail) — évite les id dupliqués. Le
    # Turbo Stream cible les DEUX portées : celle absente est un no-op silencieux,
    # les deux présentes restent synchronisées.
    def nursery_batch_control_id(batch, scope = nil)
      scope ? "nursery-batch-control-#{scope}-#{batch.id}" : "nursery-batch-control-#{batch.id}"
    end

    def nursery_qty_input_id(batch, scope = nil)
      scope ? "cart-qty-batch-#{scope}-#{batch.id}" : "cart-qty-batch-#{batch.id}"
    end

    # Clé/DOM id du badge « X au panier » d'une LIGNE (groupe variété-sinon-espèce).
    def nursery_group_key(species_id, variety_id)
      variety_id.present? ? "v-#{variety_id}" : "s-#{species_id}"
    end

    def nursery_line_cart_dom_id(species_id, variety_id)
      "nursery-line-cart-#{nursery_group_key(species_id, variety_id)}"
    end

    # ── Dates FR (« 12 mars 2026 ») ─────────────────────────────────────────────
    def nursery_date(date) = date && l(date.to_date, format: "%-d %B %Y")

    # ── Format d'un lot (contenant · prix) sur une carte ────────────────────────
    def nursery_format_label(batch)
      container = batch.container&.display_name.presence
      price = nursery_euros(batch.price_cents)
      [ container, price ].compact.join(" · ").presence || t("my_semisto.nursery.catalog.format_unknown")
    end

    # ── Statut d'une commande (FR : Nouvelle / En préparation / Prête / …) ───────
    def nursery_order_status_label(status) = t("my_semisto.nursery.orders.status.#{status}")
    def nursery_order_status_color(status)
      { "new" => "#EF9B0D", "processing" => "#5B5781", "ready" => "#2D6A4F",
        "picked_up" => "#a89f92", "cancelled" => "#B01A19" }.fetch(status.to_s, "#a89f92")
    end

    # Phrase de statut CHALEUREUSE (§3 — pas de stepper graphique côté membre).
    # « PEP-2026-0042 est en préparation… » ; `number: false` là où le n° est déjà
    # affiché juste au-dessus (page commande) pour ne pas le répéter.
    def nursery_order_status_phrase(order, number: true)
      sentence = t("my_semisto.nursery.orders.phrase.#{order.status}")
      number ? "#{order.order_number} #{sentence}" : sentence
    end

    # Style inline d'une pastille de statut : fond teinté à ~9 %, point plein dans
    # la couleur d'origine, TEXTE assombri (l'ambre pur ne tient pas le contraste
    # AA sur fond clair — même remède que l'encre #7a5200 du wallet).
    def nursery_chip_style(color)
      "background: #{color}18; color: color-mix(in srgb, #{color} 50%, #3b3630)"
    end

    # ── Réservation partielle visible (§5) ──────────────────────────────────────
    # Une ligne est « non réservée » si la commande a été traitée (au-delà de
    # `new`) et que la quantité immobilisée reste sous la quantité demandée.
    def nursery_line_unreserved?(order, line)
      return false if order.new? || order.cancelled?

      line.reserved_quantity.to_i < line.quantity.to_i
    end

    def nursery_order_partial?(order)
      return false if order.new? || order.cancelled?

      order.order_lines.any? { |l| nursery_line_unreserved?(order, l) }
    end

    # ── Caractéristiques botaniques (fiche) — CE QUE PLANTO A, jamais inventé ────
    # Renvoie [[label, valeur], …] pour les seules colonnes renseignées.
    def nursery_botanical_rows(species)
      rows = []
      rows << [ t("planto.columns.species.plant_type"), planto_value(:plant_type, species.plant_type) ] if species.plant_type.present?
      rows << [ t("planto.columns.species.strate"), planto_value(:strate, species.strate) ] if species.strate.present?
      rows << [ t("my_semisto.nursery.plant.habit"), species.growth_habit ] if species.growth_habit.present?
      rows << [ t("my_semisto.nursery.plant.dimensions"), nursery_dimensions(species) ] if nursery_dimensions(species).present?
      rows << [ t("my_semisto.nursery.plant.exposure"), nursery_exposures(species) ] if nursery_exposures(species).present?
      rows << [ t("planto.columns.species.hardiness"), species.hardiness ] if species.hardiness.present?
      rows << [ t("planto.columns.species.foliage_type"), planto_value(:foliage_type, species.foliage_type) ] if species.foliage_type.present?
      rows << [ t("planto.columns.species.life_cycle"), planto_value(:life_cycle, species.life_cycle) ] if species.life_cycle.present?
      rows << [ t("planto.columns.species.edible_rating"), nursery_edible(species) ] if species.edible?
      rows.reject { |_l, v| v.blank? }
    end

    def planto_value(kind, code)
      return nil if code.blank?

      t("planto.values.#{kind}.#{code}", default: code.to_s.humanize)
    end

    def nursery_dimensions(species)
      species.height_description.presence || nursery_cm_range(species.height_min_cm, species.height_max_cm)
    end

    def nursery_cm_range(min, max)
      return nil if min.blank? && max.blank?
      return "#{max} cm" if min.blank?
      return "#{min} cm" if max.blank?

      min == max ? "#{min} cm" : "#{min}–#{max} cm"
    end

    def nursery_exposures(species)
      Array(species.exposures).map { |code| t("planto.values.exposure.#{code}", default: code) }.join(", ").presence
    end

    # Comestibilité : note /5 + parties comestibles (labels Planto).
    def nursery_edible(species)
      parts = Array(species.edible_parts).map { |p| t("planto.values.plant_parts.#{p}", default: p) }
      note  = t("my_semisto.nursery.plant.edible_rating", rating: species.edible_rating)
      parts.any? ? "#{note} · #{parts.join(', ')}" : note
    end

    # ── Calendrier (fiche/modale) — 12 mois marqués, jamais SEULEMENT de la couleur ─
    # Lignes du calendrier de la fiche : [libellé FR, valeur jsonb, teinte]. Une ligne
    # n'est rendue que si elle porte au moins un mois. `planting_seasons` est en
    # SAISONS (pas en mois) → étalé sur les mois de la saison (cf. NURSERY_SEASON_MONTHS).
    NURSERY_CALENDAR = [
      [ :flowering, :flowering_months, "#5B5781" ], # floraison — prune
      [ :fruiting,  :fruiting_months,  "#2D6A4F" ], # fructification — vert marque
      [ :harvest,   :harvest_months,   "#EF9B0D" ], # récolte — ambre pépinière
      [ :planting,  :planting_seasons, "#234766" ], # plantation — bleu implémentation
      [ :pruning,   :pruning_months,   "#8a6d1f" ]  # taille — bronze
    ].freeze

    # Saison → mois couverts (import legacy : jsonb tantôt en mois, tantôt en saison).
    NURSERY_SEASON_MONTHS = {
      "spring" => [ 3, 4, 5 ],   "printemps" => [ 3, 4, 5 ],   "primavera" => [ 3, 4, 5 ],
      "summer" => [ 6, 7, 8 ],   "été" => [ 6, 7, 8 ], "ete" => [ 6, 7, 8 ], "estiu" => [ 6, 7, 8 ],
      "autumn" => [ 9, 10, 11 ], "fall" => [ 9, 10, 11 ], "automne" => [ 9, 10, 11 ], "tardor" => [ 9, 10, 11 ],
      "winter" => [ 12, 1, 2 ],  "hiver" => [ 12, 1, 2 ], "hivern" => [ 12, 1, 2 ]
    }.freeze

    # Mois actifs (1-12) d'une valeur calendrier jsonb hétérogène : décode les mois
    # (via PlantoRecordHelper::MONTHS — EN/FR, abrégés ou complets) ET étale les saisons.
    def nursery_month_set(value)
      tokens = planto_list(value)
      months  = tokens.filter_map { |tok| PlantoRecordHelper::MONTHS[tok.downcase] }
      months += tokens.flat_map { |tok| NURSERY_SEASON_MONTHS[tok.downcase] || [] }
      months.uniq.sort.to_set
    end

    # Lignes calendrier à rendre. `only:` restreint aux clés voulues (modale compacte).
    def nursery_calendar_rows(species, only: nil)
      NURSERY_CALENDAR.filter_map do |key, attr, tone|
        next if only && !only.include?(key)

        value = species.public_send(attr)
        next if nursery_month_set(value).empty?

        [ t("my_semisto.nursery.plant.calendar.#{key}"), value, tone ]
      end
    end

    def nursery_has_calendar?(species) = nursery_calendar_rows(species).any?

    # Bande 12 mois accessible : chaque mois porte son INITIALE (info non colorée) ;
    # les mois actifs sont pleins (teinte), les autres estompés. aria-label = liste FR
    # des mois actifs (lecteurs d'écran). Teinte en style inline (indépendant du safelist
    # Tailwind). nil si aucun mois (la ligne appelante ne s'affiche alors pas).
    def nursery_month_strip(value, tone:)
      active = nursery_month_set(value)
      return if active.empty?

      initials = PlantoRecordHelper::MONTH_INITIALS
      names = active.to_a.sort.map { |m| t("date.month_names")[m] }.join(", ")
      tag.div(class: "flex gap-0.5", role: "img", "aria-label": names) do
        safe_join((1..12).map do |m|
          on = active.include?(m)
          tag.span(initials[m - 1],
            class: "flex h-5 flex-1 items-center justify-center rounded-[3px] text-glyph font-semibold #{on ? 'text-white' : 'text-loam-300'}",
            style: on ? "background: #{tone}" : "background: #efece6")
        end)
      end
    end

    # ── Note gustative (variété) — étoiles pleines + aria-label ──────────────────
    def nursery_taste_stars(rating)
      rating = rating.to_i
      return if rating < 1

      tag.span(class: "inline-flex items-center gap-0.5 align-middle", role: "img",
               "aria-label": t("my_semisto.nursery.plant.taste_rating", rating: rating)) do
        safe_join(1.upto(5).map { |i| nursery_star(i <= rating) })
      end
    end

    def nursery_star(filled)
      content_tag(:svg,
        tag.path(d: "M12 2l2.9 6.26L22 9.27l-5 4.87 1.18 6.88L12 17.77 5.82 21l1.18-6.88-5-4.87 7.1-1.01z"),
        width: 15, height: 15, viewBox: "0 0 24 24", fill: (filled ? "#EF9B0D" : "#e2ddd3"),
        class: "flex-none", "aria-hidden": "true")
    end

    # ── Attribution photo (obligation morale/légale) : « © auteur · plateforme · licence » ─
    # Les photos viennent de plateformes EXTERNES → on crédite dès qu'on sait quelque
    # chose (auteur, plateforme ou licence). nil si aucune info à créditer.
    def nursery_photo_credit(photo)
      return nil if photo.nil?

      author   = photo.attribution_author.to_s.strip.presence
      platform = photo.source_platform.to_s.strip.presence
      license  = photo.license.to_s.strip.presence
      return nil if author.nil? && platform.nil? && license.nil?

      parts = []
      parts << t("my_semisto.nursery.plant.photo.credit", author: author) if author
      parts << platform if platform
      parts << license  if license
      parts.join(" · ")
    end

    # Texte alternatif d'une photo de plante (nom commun sinon latin).
    def nursery_photo_alt(group)
      t("my_semisto.nursery.plant.photo.alt", name: (group.common_name.presence || group.latin_name))
    end
  end
end
