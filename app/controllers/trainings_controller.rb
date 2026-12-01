# RÉGLAGES DE LA FORMATION — l'administratif de l'outil « Formation » d'un projet
# `kind: academy` (epic #1013, phase 1 ; ISC-837/838).
#
# Ces champs (type & lieu, statut, tarifs, places, mode d'inscription, drapeaux,
# animateurs, accès My Semisto, checklist, album, bilan, gabarit) s'écrivaient
# depuis `Academio::ActivitiesController`, c'est-à-dire depuis une LENTILLE, dans
# un autre shell, derrière un grant d'interface. Ils décrivent pourtant le projet
# lui-même : ils appartiennent au projet, et l'accès est l'appartenance au projet
# — mêmes droits pour tous ses membres, sans aucun `InterfaceGrant` (décision
# Michael du 2026-09-01).
#
# La garde est `accessible_projects` : un non-membre d'un projet `invite_only` et
# un utilisateur d'un autre hub obtiennent tous deux un 404 (RecordNotFound), pas
# un refus qui confirmerait l'existence de l'activité.
class TrainingsController < ApplicationController
  before_action :require_hub
  before_action :set_activity

  # L'écran « Réglages de la formation », atteint par le ••• de l'outil. Il
  # rassemble EN UNE PAGE les formulaires qui, sur l'ancienne fiche Academio,
  # s'empilaient sous le contenu vivant (« 1 400 px de formulaires avant le
  # contenu réel », passe CDO 2026-07-06).
  def edit
    load_referentials
    @list_rec = @activity.training_root
    tariffs = @list_rec&.recordable&.categories || []
    @base_tariff = tariffs.first
    @other_tariffs = tariffs.drop(1)
    # Les packs se règlent ici, sous les tarifs : mêmes données que la page de l'outil.
    if @list_rec
      @categories = @list_rec.children.where(recordable_type: "ParticipantCategory").active.order(:created_at)
      @packs = @list_rec.children.where(recordable_type: "TrainingPack").active.includes(:recordable).order(:created_at).to_a
      @participants = @list_rec.children.where(recordable_type: "Participant").active
                               .includes(recordable: :contact).order(:created_at).to_a
    end
  end

  def update
    @activity.update_training!(activity_params, creator: Current.user)
    redirect_to after_write_path, notice: t("flash.academio_activities.updated")
  rescue ActiveRecord::RecordInvalid => e
    redirect_to after_write_path, alert: e.record.errors.full_messages.to_sentence
  end

  # Pré-remplit la formation depuis le gabarit de son type (checklist, animateurs,
  # tarifs et packs par défaut). Additif et idempotent.
  def apply_template
    applied = @activity.apply_template!(creator: Current.user)
    notice = applied ? t("flash.academio_activities.template_applied") : t("flash.academio_activities.template_noop")
    redirect_to after_write_path, notice: notice
  end

  # 2026-11-04 — « SUPPRIMER LA SESSION » (une session créée en doublon).
  # La session EST un projet `kind: academy` : elle part à la corbeille du hub
  # par la même porte que « Mettre le projet à la corbeille » (#807), donc
  # restaurable depuis l'Adminland. Deux refus, vérifiés ICI et pas seulement
  # dans l'écran :
  #   • admins du hub uniquement, comme pour tout projet ;
  #   • aucune inscription : une session qui a des inscrit·es porte des
  #     paiements et un historique, elle s'ANNULE (statut « Annulée »), elle ne
  #     disparaît pas.
  def trash
    return head :forbidden unless current_membership&.admin?

    if (count = @activity.academy_participants_count).positive?
      return redirect_to edit_project_training_path(@activity),
                         alert: t("training.settings.trash.blocked", count: count)
    end

    @activity.trash!
    # Retour à la liste des activités pour qui ouvre Academy ; sinon l'accueil
    # (un admin sans le grant `academio` serait refoulé par la lentille).
    back = Current.user.granted?("academio", hub: current_hub) ? academio_activities_path : root_path
    redirect_to back, notice: t("flash.projects.trashed", name: @activity.name)
  end

  private

  # Les projets `kind: academy` que l'utilisateur courant peut OUVRIR — pas ceux
  # de son hub : l'appartenance au projet décide (ISC-444/838).
  def set_activity
    @activity = accessible_projects.active.where(kind: "academy", is_template: false).find(params[:project_id])
  end

  # On revient là d'où l'on écrit : l'écran de réglages. Le lien vers la page de
  # l'outil y est déjà — inutile d'éjecter la personne qui enchaîne deux réglages.
  #
  # Sauf depuis l'onglet « Aperçu » de la session (refonte, étape 6), où chaque
  # champ se modifie sur place : on y revient (`retour=apercu`).
  def after_write_path
    root = @activity.training_root
    return participant_list_overview_path(root) if params[:retour] == "apercu" && root

    edit_project_training_path(@activity)
  end

  def load_referentials
    @training_types = current_hub.training_types.order(:name)
    @training_locations = current_hub.training_locations.order(:name)
    # Animateurs : des CONTACTS (2026-10-07) — l'annuaire Academy, plus ceux déjà choisis.
    @facilitator_candidates = Contact.animateurs_proposables(current_hub, @activity.facilitator_ids)
    # Accès My Semisto accordés : les CONTACTS personnes du hub (organisateur,
    # formateur…). On inclut aussi les contacts déjà sélectionnés qui ne seraient
    # pas des personnes, pour ne jamais masquer un accès existant.
    @access_contacts = current_hub.contacts
                                  .where("kind = 'person' OR id = ANY(ARRAY[?]::bigint[])", @activity.access_contact_ids.presence || [ 0 ])
                                  .order(:first_name, :last_name, :organisation_name)
  end

  # Blank ("" du select « Aucun ») → nil : détache le lien. La validation
  # `training_refs_in_same_hub` du modèle refuse un référentiel d'un autre hub,
  # même si l'id était forgé hors du select (isolation stricte au modèle).
  #
  # L'Aperçu modifie aussi le NOM et les DATES de la session sur place : mêmes
  # champs, même règle que la page « Modifier le projet » (#806 — une date vidée
  # efface la date). Ils ne passent que par cette porte web ; l'API garde les
  # siens (`PATCH /projects/:id`).
  SESSION_FIELDS = %i[name starts_on ends_on].freeze

  def activity_params
    permitted = params.require(:project).permit(*Project::TRAINING_SETTINGS, *ParticipantList::BASE_PRICE_FIELDS, *SESSION_FIELDS)
    %i[starts_on ends_on].each { |cle| permitted[cle] = nil if permitted.key?(cle) && permitted[cle].blank? }
    permitted
  end
end
