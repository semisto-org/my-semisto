# F1 (retour d'usage de Michael, 2026-08-12) — L'ADDITION UNIQUE d'un projet
# design : combien de plants sont prévus, par specimen et au total.
#
# Pourquoi cet objet existe. Michael demandait de pouvoir poser des SUJETS
# ISOLÉS — le noyer au milieu du pré, le figuier contre le mur —, qu'un patch
# d'un seul plant ne loge qu'au prix de densités et d'alertes fausses. Le
# modèle le permettait déjà (`plant_markers.palette_item_id`) ; ce qui
# manquait, c'est qu'ONZE endroits additionnaient les quantités chacun de leur
# côté, tous depuis les seules lignes de composition : fiche design, suivi,
# devis, export palette, export plantation, vue Quantités, KPI de l'onglet
# Patches, étiquette de patch, coupe de strates, alertes, scène temporelle.
# Ajouter une deuxième source sans centraliser, c'était rejouer le défaut le
# plus cher de la passe designer — le devis qui chiffrait 12 cassissiers là où
# le plan en composait 300.
#
# La règle est donc : **un plant prévu est soit une part de composition, soit un
# sujet isolé, et les deux s'additionnent ici, une fois pour toutes.**
#
#   composé  = Σ quantités des lignes de composition (PatchItem) — la saisie
#              maître (D5), inchangée ;
#   isolé    = nombre de marqueurs posés SOUS LA SCÈNE (et non sous un patch)
#              qui portent un specimen de palette. Un marqueur legacy sans
#              specimen reste dessiné mais ne se compte pas : on ne sait pas
#              quelle plante il désigne, et un total faux vaut moins qu'un
#              total incomplet qui se voit.
class PlantedQuantities
  EMPTY = { composed: 0, isolated: 0, area: 0.0, uncalibrated: false }.freeze

  # L'index « Projets » de Conceptio veut le total de CHAQUE design : même
  # source, en boucle — jamais une douzième addition parallèle (cf. l'en-tête).
  def self.totals_for(designs)
    designs.index_with { |design| self.for(design).total }
  end

  # Depuis un projet design : charge tout seul (fiche, suivi, devis, exports).
  def self.for(design)
    concept = design.tools.find_by(kind: "plan")&.root_recording
    return new(concept: nil, patches: [], items_by_patch: {}, isolated_markers: []) unless
      concept&.recordable_type == "Concept"

    children = concept.children.active.preload(:recordable)
    patches = children.select { |r| r.recordable_type == "Patch" }
    new(concept: concept.recordable, patches: patches,
        items_by_patch: Recording.active.where(parent_id: patches.map(&:id), recordable_type: "PatchItem")
                                 .preload(recordable: :palette_item).group_by(&:parent_id),
        isolated_markers: children.select { |r| r.recordable_type == "PlantMarker" },
        markers_by_patch: Recording.active.where(parent_id: patches.map(&:id), recordable_type: "PlantMarker")
                                   .preload(recordable: :palette_item).group_by(&:parent_id))
  end

  # Depuis des données déjà préchargées — l'éditeur les tient toutes.
  #
  # #1320 — `markers_by_patch:` n'entre QUE dans le « posé » (`placed_by_item`).
  # Il est facultatif pour ne pas casser les appelants qui ne demandent que le
  # PRÉVU (devis, exports, suivi, fiche) : eux lisent `total` / `totals_by_item`,
  # que ce paramètre ne touche pas. Qui veut le posé le passe.
  def initialize(concept:, patches:, items_by_patch:, isolated_markers:, markers_by_patch: {})
    @concept = concept
    @patches = patches
    @items_by_patch = items_by_patch
    @isolated_markers = isolated_markers
    @markers_by_patch = markers_by_patch
  end

  # {palette_item_id => {composed:, isolated:, area:, uncalibrated:}}
  def by_item
    @by_item ||= begin
      slots = Hash.new { |h, k| h[k] = EMPTY.dup }
      area_by_patch = @patches.to_h { |rec| [ rec.id, @concept&.area_m2_of(rec.recordable.normalized_area) ] }
      @items_by_patch.each do |patch_id, lines|
        lines.each do |line|
          slot = slots[line.recordable.palette_item_id]
          slot[:composed] += line.recordable.quantity
          area_by_patch[patch_id] ? slot[:area] += area_by_patch[patch_id] : slot[:uncalibrated] = true
        end
      end
      isolated_recordings.each { |rec| slots[rec.recordable.palette_item_id][:isolated] += 1 }
      slots
    end
  end

  def slot_for(palette_item_id) = by_item.key?(palette_item_id) ? by_item[palette_item_id] : EMPTY
  def total_for(palette_item_id) = slot_for(palette_item_id).values_at(:composed, :isolated).sum
  def composed_for(palette_item_id) = slot_for(palette_item_id)[:composed]
  def isolated_for(palette_item_id) = slot_for(palette_item_id)[:isolated]

  def composed_total = by_item.values.sum { |s| s[:composed] }
  def isolated_total = by_item.values.sum { |s| s[:isolated] }
  def total = composed_total + isolated_total

  # Les specimens réellement prévus au plan — composés OU posés isolément.
  def palette_item_ids = by_item.select { |_, s| s[:composed].positive? || s[:isolated].positive? }.keys

  # {palette_item_id => quantité totale} — la forme qu'attendent le devis et
  # les exports (ils cherchent « combien de cette plante », pas le détail).
  def totals_by_item = by_item.transform_values { |s| s[:composed] + s[:isolated] }

  # Les marqueurs isolés QUI COMPTENT (specimen rattaché), triés par numéro.
  def isolated_recordings
    @isolated_recordings ||= @isolated_markers.select { |r| r.recordable.palette_item_id.present? }
                                              .sort_by { |r| r.recordable.number.to_i }
  end

  # Ceux qui restent du dessin sans specimen (legacy / D15) : dessinés, jamais
  # comptés. Les nommer évite de faire passer un total incomplet pour complet.
  def unlinked_marker_count = @isolated_markers.count { |r| r.recordable.palette_item_id.blank? }

  # ── #1320 : LE POSÉ, une addition et une seule ────────────────────────────
  #
  # « Lorsqu'il glisse une espèce de la palette sur le plan, la liste doit lui
  # permettre de voir si tous les spécimens prévus ont été placés ou s'il en
  # reste » (Michael, 2026-09-19, après la visio avec Gaëtan).
  #
  # Le POSÉ n'est ni `composed` ni `isolated` : c'est **le nombre de ronds sur
  # le plan**. `composed_for` compte des LIGNES DE COMPOSITION (« ce patch
  # prévoit 12 cassissiers ») — une intention de surface, pas des plants
  # dessinés ; `isolated_for` ne voit que les sujets hors patch. L'unité du
  # placement est le MARQUEUR, et un marqueur dans un patch compte autant qu'un
  # marqueur isolé : le designer qui a posé 3 choux sur les 5 prévus en a posé
  # 3, qu'ils soient tombés dans un patch ou sur la pelouse.
  #
  # Une seule addition, lue par la ligne du rail ET par le total d'en-tête —
  # c'est la règle de cet objet depuis F1, et ce compteur ne l'ouvre pas une
  # douzième fois dans la vue.
  #
  # {palette_item_id => nombre de PlantMarker actifs rattachés à cet item}
  def placed_by_item
    @placed_by_item ||= placed_marker_recordings.each_with_object(Hash.new(0)) do |rec, counts|
      counts[rec.recordable.palette_item_id] += 1
    end
  end

  def placed_for(palette_item_id) = placed_by_item[palette_item_id].to_i
  def placed_total = placed_by_item.values.sum

  private

  # Isolés + enfants de patch, sans les marqueurs sans specimen (ils restent
  # dessinés et se disent à part, `unlinked_marker_count`). La corbeille est
  # déjà exclue en amont : les deux collections viennent de `Recording.active`.
  def placed_marker_recordings
    @placed_marker_recordings ||=
      (@isolated_markers + @markers_by_patch.values.flatten)
        .select { |r| r.recordable.palette_item_id.present? }
  end
end
