# 7b.4-V1 T3 (ISC-494) — le moteur d'alertes de cohérence d'une scène Concept.
# Recalcul à chaque rendu (jamais persisté : une alerte est une lecture, pas un
# état), messages canoniques du PRD §6.12, trois niveaux. Une alerte attire
# l'attention — elle ne bloque jamais l'enregistrement (principe produit 2).
# La règle `Appro` s'activera au branchement du stock (v1.x).
class ConceptAlerts
  LEVELS = %w[blocking warning info].freeze
  # `substitute_for` : l'item concerné quand une alerte d'appro peut se résoudre
  # en changeant de plante. L'écran en fait un lien vers la pépinière — jamais un
  # remplacement automatique (principe 2 : l'outil ne décide pas à notre place).
  Alert = Data.define(:level, :rule, :message, :patch_recording, :substitute_for) do
    # `patch_recording` est nil pour une alerte de projet (le sol) : elle ne
    # pointe pas une zone, elle les concerne toutes.
    def initialize(level:, rule:, message:, patch_recording: nil, substitute_for: nil)
      super
    end
  end

  # `patches` : recordings de Patch (recordable préchargé) ; `items_by_patch` :
  # hash recording_id → recordings de PatchItem (recordable + palette_item
  # préchargés) — le contrôleur précharge, le moteur ne requête jamais.
  # `availability` : {palette_item_id => NurseryAvailability::Entry} — absent
  # de la map = pas de données pépinière (jamais une fausse rupture).
  # `soil_samples` : les `SoilSample` du projet. Le drapeau « polluant » est la
  # seule donnée qui peut ARRÊTER un jardin-forêt nourricier — il ne peut pas
  # rester sur son propre onglet pendant qu'on compose des comestibles ailleurs.
  def initialize(concept:, patches:, items_by_patch:, availability: {}, soil_samples: [])
    @concept = concept
    @patches = patches
    @items_by_patch = items_by_patch
    @availability = availability
    @soil_samples = soil_samples
  end

  def alerts
    @alerts ||= (soil_alerts + @patches.flat_map { |recording| alerts_for(recording) })
                .sort_by { |a| LEVELS.index(a.level) }
  end

  # Une alerte de PROJET : elle ne pointe aucun patch, elle les concerne tous.
  def project_alerts = alerts.select { |a| a.patch_recording.nil? }

  def counts = @counts ||= alerts.group_by(&:level).transform_values(&:size)

  # Le pire niveau d'un patch — la pastille de son étiquette canvas et de sa
  # ligne de tableau. Nil quand le patch est sain. Une alerte de projet n'y
  # entre pas : elle ne désigne aucune zone en particulier.
  def worst_for(recording_id)
    levels = for_patch(recording_id).map(&:level)
    levels.min_by { |l| LEVELS.index(l) }
  end

  def for_patch(recording_id) = alerts.select { |a| a.patch_recording&.id == recording_id }

  private

  # LE SOL PARLE LÀ OÙ L'ON PLANTE.
  #
  # `SoilSample#pollutant_flag` porte, de l'aveu même du modèle, « la seule
  # donnée qui peut arrêter un projet de jardin-forêt nourricier ». Elle ne
  # vivait que sur l'onglet Sol de l'analyse : on pouvait composer trois cents
  # comestibles sans que rien ne la rappelle. Une analyse qu'on range n'est pas
  # une analyse — elle doit revenir au moment où l'on décide.
  def soil_alerts
    @soil_samples.to_a.select(&:pollutant_flag?).map do |sample|
      Alert.new(level: "blocking", rule: "soil",
                message: I18n.t("conceptio.alerts.soil_pollutant",
                                location: sample.location_label.presence || I18n.t("conceptio.alerts.soil_unnamed"),
                                status: I18n.t("conceptio.analysis.soil.lab_statuses.#{sample.lab_status}").downcase))
    end
  end

  def alerts_for(recording)
    patch = recording.recordable
    area = @concept.area_m2_of(patch.normalized_area)
    items = (@items_by_patch[recording.id] || []).map(&:recordable)
    found = []
    found << scale_alert(recording) if area.nil?
    items.each do |item|
      found.concat(status_alerts(patch, item, recording))
      found.concat(supply_alerts(item, recording))
    end
    found.concat(density_alerts(items, area, recording))
    found
  end

  def scale_alert(recording)
    Alert.new(level: "warning", rule: "scale",
              message: I18n.t("conceptio.alerts.scale"), patch_recording: recording)
  end

  # Un patch VALIDÉ ne devrait contenir que des specimens validés — un écarté
  # est une contradiction (bloquant), un simple proposé un oubli (avertissement).
  def status_alerts(patch, item, recording)
    return [] unless patch.validated?
    palette_item = item.palette_item
    if palette_item.discarded?
      [ Alert.new(level: "blocking", rule: "status",
                  message: I18n.t("conceptio.alerts.status_discarded", name: palette_item.display_name),
                  patch_recording: recording) ]
    elsif palette_item.proposed?
      [ Alert.new(level: "warning", rule: "status",
                  message: I18n.t("conceptio.alerts.status_proposed", name: palette_item.display_name),
                  patch_recording: recording) ]
    else
      []
    end
  end

  # Densité résultante (D5 : elle se CALCule depuis la quantité saisie) hors de
  # la plage de référence — qui décrit une STRATE, pas une espèce (PRD §6.12 :
  # « plages de densité PAR STRATE »).
  #
  # Juger espèce par espèce, ce que faisait la règle jusqu'ici, se trompait deux
  # fois. Dans un jardin-forêt un patch mélange par principe plusieurs espèces
  # d'une même strate : chacune ne porte alors qu'une fraction de la densité de
  # la strate, et TOUTES tombaient hors plage — 15 avertissements sur 16 lignes
  # dans le jardin de démonstration, un panneau qu'on apprend à ne plus lire. Et
  # symétriquement, une strate réellement surdensifiée passait inaperçue dès
  # qu'elle se répartissait sur deux espèces (2 × 1,7/m² en herbacée = 3,4/m²,
  # au-dessus de la plage 0,3–3, aucune alerte).
  #
  # On juge donc le TOTAL de la strate sur le patch. Une espèce qui dépasse le
  # plafond à elle seule garde son alerte nommée : c'est la ligne à corriger, et
  # elle rend l'alerte de strate redondante — on ne dit pas deux fois la même
  # chose. Une strate sans plage (aquatique) n'alerte pas ; un total à zéro plant
  # est un brouillon, pas une incohérence.
  def density_alerts(items, area, recording)
    return [] if area.nil? || area.zero?
    items.group_by { |item| item.palette_item.strata }.flat_map do |strata, group|
      range = StrataDensity.range_for(strata)
      next [] unless range
      total = group.sum(&:quantity)
      next [] if total < 1
      strata_label = group.first.palette_item.strata_label

      gourmands = group.select { |item| item.quantity >= 1 && item.quantity / area > range.max }
      found = gourmands.map do |item|
        density_alert("density_item_high", recording, range, item.quantity / area, strata_label,
                      name: item.palette_item.display_name)
      end

      density = total / area
      if density < range.min
        found << density_alert("density_low", recording, range, density, strata_label)
      elsif density > range.max && gourmands.empty?
        found << density_alert("density_high", recording, range, density, strata_label)
      end
      found
    end
  end

  def density_alert(key, recording, range, density, strata_label, name: nil)
    Alert.new(level: "warning", rule: "density", patch_recording: recording,
              message: I18n.t("conceptio.alerts.#{key}", name: name, strata: strata_label,
                                                         density: readable_density(density, range),
                                                         min: format_density(range.min), max: format_density(range.max)))
  end

  # T8a puis T7 V1.x (D6/D14, ISC-528) — la règle Appro sur le stock RÉEL. Quatre
  # situations, du plus grave au plus discret : plus disponible, sur commande,
  # pas assez pour ce qu'on a composé, et prix qui a bougé depuis la saisie.
  # Silence sans données : un item sans lot connu n'est pas une rupture.
  def supply_alerts(item, recording)
    entry = @availability[item.palette_item_id]
    return [] unless entry
    palette_item = item.palette_item

    case entry.status
    when "out"
      [ alert("blocking", I18n.t("conceptio.alerts.supply_out", name: palette_item.display_name), recording, palette_item) ]
    when "on_order"
      [ alert("info", I18n.t("conceptio.alerts.supply_on_order", name: palette_item.display_name), recording, palette_item) ]
    else
      in_stock_alerts(item, entry, palette_item, recording)
    end
  end

  # En stock, mais pas forcément assez, ni au prix qu'on avait noté.
  def in_stock_alerts(item, entry, palette_item, recording)
    alerts = []
    demande = item.quantity.to_i

    if demande > entry.quantity.to_i
      alerts << alert("warning",
                      I18n.t("conceptio.alerts.supply_short", name: palette_item.display_name,
                                                              wanted: demande, available: entry.quantity.to_i),
                      recording, palette_item)
    end

    saisi = palette_item.unit_price_cents.to_i
    courant = entry.price_cents.to_i
    if saisi.positive? && courant.positive? && saisi != courant
      alerts << alert("warning",
                      I18n.t("conceptio.alerts.supply_price_changed", name: palette_item.display_name,
                                                                      old: euros(saisi), new: euros(courant)),
                      recording, nil)
    end

    alerts
  end

  def alert(level, message, recording, substitute_for)
    Alert.new(level: level, rule: "supply", message: message,
              patch_recording: recording, substitute_for: substitute_for)
  end

  def euros(cents)
    ActiveSupport::NumberHelper.number_to_currency(cents / 100.0, unit: "€", format: "%n %u", precision: 2)
  end

  def format_density(value, precision = 2)
    ActiveSupport::NumberHelper.number_to_rounded(value, precision: precision, strip_insignificant_zeros: true)
  end

  # « Noyer commun : 0,01/m² hors plage 0,01–0,1 » — deux décimales suffisaient à
  # faire mentir le message : 0,00885 s'affichait pile sur la borne qu'il violait,
  # et le designer lisait une contradiction. On montre juste assez de décimales
  # pour que le nombre lu soit visiblement hors de la plage lue.
  def readable_density(value, range)
    precision = (2..4).find { |p| value.round(p) < range.min || value.round(p) > range.max } || 4
    format_density(value, precision)
  end
end
