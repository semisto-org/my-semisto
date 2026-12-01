# D15 — remplace PlansController : la scène Concept est la racine de l'outil
# « Conception » du projet design (patches, composition, calques : l'éditeur).
#
# Epic #1014 (ISC-843) — sa page N'EST PLUS un second éditeur au rabais (fond de
# plan + marqueurs, doublon exact de l'éditeur plein écran) : c'est le TABLEAU DE
# BORD de la conception, dans le shell Projecto. Elle porte ce que portait la
# fiche Conceptio — phase et son historique, chiffres, porteurs, activité spine,
# champs du design — et les portes vers l'éditeur, l'analyse, les devis, les
# photos, le suivi et le plan PDF. Un designer ne change plus de shell.
class ConceptsController < ApplicationController
  include ConceptionEditorRole

  before_action :require_hub

  def show
    @concept = visible_recording!("Concept", params[:id], scope: design_readable_recordings)
    @design = @concept.bucket
    # Une scène `Concept` hors projet design (import legacy, projet reclassé) n'a
    # ni phase, ni porteurs, ni devis : la page se réduit à son en-tête.
    return unless @design.design?

    @transitions = recordings_of("PhaseTransition").sort_by(&:id).reverse.first(3)
    # F1 — l'addition unique : composition + sujets isolés (`PlantedQuantities`
    # est LA source ; jamais une addition parallèle).
    @plants_total = PlantedQuantities.for(@design).total
    # ISC-509 — ce qui s'est passé sur ce design, par la spine : le même flux que
    # Projecto, pas un second à maintenir.
    @activity = Event.where(bucket_id: @design.id).recent.limit(12)
    # V1.x T4 (D8) — les porteurs du projet, et les contacts qu'on peut encore
    # désigner (le CRM du hub, moins ceux déjà là).
    # #1179 — `linked_organisations` entre dans le préchargement avec la carte de
    # porteur : elle affiche l'organisation, et se rabat sur la première
    # organisation liée quand `organisation_name` est vide. Sans ce préchargement,
    # chaque porteur sans raison sociale coûtait sa propre requête.
    @holders = @design.project_holders.primary_first
                      .includes(contact: [ :member, :linked_organisations ]).to_a
    # #1174 — le <select> est le REPLI SANS JS du typeahead : il porte donc tout le
    # CRM, et plus une tranche de 200 qui tronquait la liste sans le dire. L'ordre
    # est celui de ce qu'on lit (`tries_par_nom_affiche`), pas celui d'une colonne qui,
    # sur les fiches importées à l'envers, n'est pas celle affichée.
    @holder_candidates = current_hub.contacts.where.not(id: @holders.map(&:contact_id))
                                    .tries_par_nom_affiche.to_a
    # La Palette végétale n'a PAS de tuile dans le dock d'un projet design : sans
    # cette section, ses écrans n'auraient plus de porte depuis le projet.
    @palettes = recordings_of("Palette")
    @plans = recordings_of("Concept")
    @hours = hours_total
    # ISC-221 — part de la palette réellement rattachée au catalogue Planto : une
    # palette entièrement rattachée est chiffrable et commandable, une palette en
    # saisie libre ne l'est pas. Le chiffre rend l'écart visible.
    items = design_readable_recordings.active
                                      .where(recordable_type: "PaletteItem", bucket_id: @design.id)
                                      .preload(:recordable).filter_map(&:recordable)
    @palette_items_count = items.size
    @catalogued_count = items.count(&:catalogued?)
  end

  def update
    concept = visible_recording!("Concept", params[:id], scope: design_readable_recordings)
    # T7b (ISC-503) — le rôle Lecteur de l'éditeur Conception bloque aussi le
    # fond et le calage. La VÉRITÉ du refus vit dans `ConceptionEditorRole`,
    # partagée avec la lentille et l'outil du projet — et depuis #1059 elle porte
    # aussi le coordinateur non-membre, qui reçoit son propre message (il ne peut
    # pas « repasser en éditeur », le lui dire serait une fausse piste).
    @concept = concept
    return unless ensure_editor!(concept.bucket_id)

    # #1325 (ISC-1372/1373) — LE FOND N'EST PLUS ICI. Téléverser une image et
    # l'orienter sont devenus des gestes DE FOND, pas de scène : une scène porte
    # une liste, et chaque fond a son orientation et sa pose
    # (`Conception::BackgroundsController`). Ce qui reste sur la scène est ce qui
    # a toujours été à elle : l'échelle et l'ancrage géographique.
    #
    # L'ajustement d'échelle (largeur saisie, pas en pourcentage, données de
    # vol, segment tracé — T6 ISC-496) : l'aiguillage vit au modèle
    # (`Concept#recalibrate!`), que l'API appelle aussi.
    segment = params.dig(:concept, :calibrate)
    fait = concept.recordable.recalibrate!(
      scene_width_m: params.dig(:concept, :scene_width_m),
      rescale_percent: params.dig(:concept, :rescale_percent),
      from_drone: params.dig(:concept, :calibrate_from_drone),
      segment: (segment.permit(:ax, :ay, :bx, :by, :distance_m) if segment.respond_to?(:permit))
    )
    notice = case fait
    when :rescaled then t("flash.concepts.rescaled")
    when :calibrated_from_drone then t("flash.concepts.calibrated_from_drone")
    when :calibrated then t("flash.concepts.calibrated")
    end
    return redirect_back fallback_location: concept_path(concept), notice: notice if notice
    # Un geste sans paramètre reconnu : on revient d'où l'on vient, sans rien dire
    # d'autre que « c'est enregistré » — le cas n'arrive que d'un formulaire vide.
    redirect_back fallback_location: concept_path(concept), notice: t("flash.concepts.background_updated")
  rescue ActiveRecord::RecordInvalid
    redirect_back fallback_location: concept_path(concept), alert: t("flash.concepts.calibration_invalid")
  end

  private

  # #1059 (ISC-949) — LA PAGE DE L'OUTIL S'OUVRE EN LECTURE À LA COORDINATION.
  #
  # Un porteur du grant `conceptio` clique une ligne de Design Labs et entre dans
  # le chantier, sans en être membre. La spine reste la première règle — c'est
  # elle qui sert aussi les scènes d'un projet RECLASSÉ non-design (import
  # legacy), que la coordination ne borne pas ; le scope de coordination s'ajoute
  # à côté, borné au hub ∩ design ∩ actif.
  def design_readable_recordings
    Recording.readable_with_design_coordination(Current.user, current_hub)
  end

  # Un refus d'écriture rentre sur la page de l'outil, jamais à la racine.
  def default_editor_fallback_path = @concept ? concept_path(@concept) : root_path

  def recordings_of(type)
    design_readable_recordings.active
                              .where(recordable_type: type, bucket_id: @design.id)
                              .preload(:recordable).to_a
  end

  # Les heures d'un design viennent des Timesheet du projet — mêmes écritures que
  # le Reporting, pas un agrégat parallèle qui divergerait.
  def hours_total
    design_readable_recordings.active
                              .where(recordable_type: "Timesheet", bucket_id: @design.id)
                              .preload(:recordable)
                              .sum { |r| r.recordable.hours.to_f }
  end
end
