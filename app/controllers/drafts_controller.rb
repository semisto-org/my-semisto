class DraftsController < ApplicationController
  include RecordingRouting
  before_action :require_hub
  before_action :set_draft, only: [ :edit, :update, :destroy, :publish, :unschedule ]

  # La liste vit en React (`/app/brouillons`), et « Nouveau brouillon » sans
  # destination aussi (`?ancienne=1` y mène, `/app/brouillons/nouveau`). Un
  # brouillon d'avant #787 se range dans un projet depuis sa page React. La page
  # v1 ne se rend plus que sous `?v1=1` : aucun lien n'y mène, seuls ses tests
  # (formulaires v1, confirmation de suppression) la gardent en vie.
  def index
    if params[:v1].blank?
      flash.keep
      return redirect_to(params[:ancienne].present? ? "/app/brouillons/nouveau" : "/app/brouillons")
    end

    @drafts = Current.user.drafts.where(hub: current_hub).order(updated_at: :desc)
                         .with_rich_text_body.includes(:message_category)
    # Le `select` de tableau ne sert PLUS qu'aux brouillons d'avant #787/#788, ceux
    # qui n'ont jamais retenu de destination. Un brouillon né depuis retombe là
    # d'où il vient, sans qu'on le lui redemande.
    @boards = visible_recordings.where(recordable_type: "MessageBoard").active.includes(:bucket) if @drafts.any?(&:homeless?)
  end

  def create
    # 1130 — accept the message composer's shape too ("Enregistrer le brouillon"
    # posts message[title]/message[body] here instead of publishing).
    src = params[:draft] || params[:message] || {}
    # #787 — quand le brouillon vient du composeur d'un TABLEAU, il retient ce
    # tableau : c'est la destination qui manquait, et sans elle un brouillon de
    # message ne peut pas être publié par le job d'échéance.
    board = (visible_recordings.where(recordable_type: "MessageBoard").find_by(id: params[:message_board_id]) if params[:message_board_id].present?)
    draft = Current.user.drafts.new(hub: current_hub, title: src[:title], body: src[:body],
                                    message_board_recording: board)
    # #788 — et sa catégorie, et son mode de notification : le composeur les pose,
    # le brouillon les garde, l'édition les rejoue. Trois choix qui tombaient dans
    # le vide entre « Enregistrer le brouillon » et « Publier ».
    apply_composer_choices(draft, src[:message_category_id])
    if draft.save
      redirect_to drafts_path, notice: t("flash.drafts.saved")
    else
      redirect_to drafts_path(v1: 1), alert: draft.errors.full_messages.to_sentence
    end
  end

  # #788 — rouvrir un brouillon dans le composeur de son genre. La destination est
  # déjà connue : on n'en redemande pas, on la RAPPELLE en tête de l'écran.
  def edit
    # Reprendre un brouillon se fait en React (son composeur, ou la page libre d'un
    # brouillon sans destination). L'éditeur v1 ne garde que ce que l'éditeur de
    # l'app ne sait pas relire (une pièce qui n'est pas un fichier, un filet…).
    adresse = MesBrouillons.adresse_v2(Current.user, @draft)
    # La page libre d'un brouillon sans destination dit son hub ; un composeur de projet le sait.
    return redirect_to("/app#{adresse}#{"?hub=#{@draft.hub_id}" unless adresse.include?("?")}") if adresse && request.get?

    load_editor
  end

  def update
    attrs = params.require(:draft).permit(:title, :body)
    @draft.title = attrs[:title]
    @draft.body = attrs[:body]
    apply_composer_choices(@draft, params.dig(:draft, :message_category_id))

    if @draft.save
      # « Publier » depuis l'écran d'édition : on enregistre d'abord, on publie
      # ensuite — sinon une correction de dernière minute partirait à la trappe.
      return publish_now if params[:commit_action] == "publish"

      redirect_to drafts_path, notice: t("flash.drafts.updated")
    else
      load_editor
      flash.now[:alert] = @draft.errors.full_messages.to_sentence
      render :edit, status: :unprocessable_entity
    end
  end

  # #789 — donner un brouillon à relire. Le jeton naît ICI, sur un geste explicite
  # de l'auteur : engendrer un jeton à l'affichage de la liste, c'est écrire sur
  # un GET et distribuer des liens que personne n'a demandés.
  def share
    draft = Current.user.drafts.where(hub: current_hub).find(params[:id])
    draft.share!
    redirect_to drafts_path, notice: t("flash.drafts.shared")
  end

  # Le brouillon en LECTURE SEULE, pour relecture. Deux verrous, tous deux
  # nécessaires : un jeton valide (il dit QUEL brouillon) et l'accès au projet de
  # destination (il dit QUI a le droit de lire). Le second passe par
  # `visible_recordings` — c'est-à-dire `Recording.visible_to`, donc
  # `Project.accessible_to` DANS le hub courant : un lien qui traverserait un hub
  # ne s'ouvre pas, même pour quelqu'un qui appartient aux deux.
  #
  # Un seul motif de refus rendu, volontairement : distinguer « jeton inconnu » de
  # « pas ton projet » confirmerait à un lecteur qu'un jeton a existé.
  def show
    @draft = Draft.shared_with(params[:token])
    return head(:not_found) unless @draft

    # Un brouillon sans destination n'a pas de projet où mesurer l'accès — donc
    # aucune règle à appliquer, donc rien à ouvrir.
    destination = @draft.destination
    return head(:not_found) unless destination
    return head(:not_found) unless visible_recordings.exists?(id: destination.id)

    # La relecture se lit en React ; l'API y rejoue les mêmes deux verrous.
    redirect_to @draft.share_path
  end

  def destroy
    @draft.destroy
    redirect_to drafts_path, notice: t("flash.drafts.deleted")
  end

  def publish
    publish_now
  end

  # ISC-159 — annuler une programmation : le document redevient un brouillon
  # ordinaire. Rien à défaire, il n'a jamais cessé d'en être un.
  def unschedule
    @draft.update!(publish_at: nil)
    redirect_to drafts_path, notice: t("flash.drafts.unscheduled")
  end

  private

  def set_draft
    @draft = Current.user.drafts.where(hub: current_hub).find(params[:id])
  end

  # Ce dont l'écran d'édition a besoin. `@back_path` se calcule ICI plutôt que dans
  # la vue : `recording_redirect_path` est la table de routage des recordings, et
  # elle vit au contrôleur — l'exposer aux vues casse la résolution des helpers.
  def load_editor
    @categories = categories_for(@draft)
    @members = @draft.destination ? @draft.destination.bucket.assignable_users.to_a : []
    @back_path = @draft.destination ? recording_redirect_path(@draft.destination) : drafts_path
  end

  # #788 — UN seul chemin de publication pour les deux genres : `Draft#publish!`,
  # celui du job d'échéance. Il y en avait deux — le bouton composait le message à
  # la main, sans catégorie ni notification, pendant que le job passait par le
  # modèle. Deux chemins pour un même geste finissent toujours par diverger.
  def publish_now
    # Brouillon d'avant #787 : pas de destination enregistrée, on accepte encore
    # celle que le `select` de la liste envoie.
    adopt_legacy_board if @draft.homeless?
    return redirect_to(drafts_path(v1: 1), alert: t("flash.drafts.needs_destination")) if @draft.homeless?

    # La destination doit rester visible pour MOI : la garde de `publish!` regarde
    # l'accès au projet, celle-ci la porte du recording (isolation de hub incluse).
    visible_recording!(@draft.document? ? "Vault" : "MessageBoard", @draft.destination.id)

    recording = @draft.publish!
    # `publish!` rend `nil` quand l'auteur a perdu l'accès au projet entre-temps :
    # le brouillon est désarmé, pas détruit — le contenu appartient à son auteur.
    return redirect_to(drafts_path(v1: 1), alert: t("flash.drafts.destination_gone")) if recording.nil?

    redirect_to recording_redirect_path(recording), notice: t("flash.drafts.published")
  end

  def adopt_legacy_board
    return if params[:message_board_id].blank?

    board = visible_recordings.where(recordable_type: "MessageBoard").find_by(id: params[:message_board_id])
    @draft.update!(message_board_recording: board) if board
  end

  # Catégorie + mode de notification, lus dans la forme du composeur. La règle
  # (catégorie revalidée contre le projet de destination) vit au modèle, que
  # l'API appelle aussi.
  def apply_composer_choices(draft, category_id)
    draft.apply_composer_choices(category_id: category_id, notify: params[:notify],
                                 notify_user_ids: params[:notify_user_ids])
  end

  def categories_for(draft)
    board = draft.message_board_recording
    return [] unless board

    MessageCategory.seed_defaults!(board.bucket)
    MySemisto::NouvellesDuMois.proposees(MessageCategory.where(bucket: board.bucket).ordered.to_a, Current.user,
                                         garder: draft.message_category)
  end
end
