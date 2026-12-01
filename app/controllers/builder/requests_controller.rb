# ISC-1135/1136 (#1181) — LA LENTILLE DU TERRANOVA BUILDER.
#
# Une demande est un `Recording` comme un autre : ce contrôleur compose, liste et
# rend ; il n'écrit NI commentaire, NI boost, NI favori, NI abonnement — tout
# cela arrive par les contrôleurs partagés de la spine, sur la fiche, sans une
# ligne de code spécifique (c'est `Recording.visible_to` qui les autorise, au
# modèle, ISC-1133).
#
# ── ISC-1140→1143 (#1182) — LA CAPTURE ────────────────────────────────────────
#
# Le même `new`/`create` sert DEUX habits : la page de la lentille et la modale
# de l'en-tête (`?modal=1`), qui vit dans un Turbo Frame posé sur n'importe
# quelle page de n'importe quel hub. Un seul formulaire, un seul chemin
# d'écriture, deux rendus — c'est pour ça que la modale n'a pas son contrôleur.
#
# LE HUB D'ORIGINE N'EST PAS UN CONTOURNEMENT DE L'ISOLATION. La modale s'ouvre
# depuis Catalunya ; la demande naît quand même dans le projet builder, qui est
# global par décision (D1, exception écrite dans `Recording.visible_to`). Ce que
# `origin_hub` garde, c'est le CONSTAT « cette gêne a été rencontrée là-bas » —
# une donnée de triage, pas une porte. Aucune demande d'un hub ne devient
# lisible depuis un autre PAR CE CHEMIN : elles le sont toutes, de partout,
# parce qu'elles vivent dans le projet builder et nulle part ailleurs.
class Builder::RequestsController < Builder::BaseController
  # ── ISC-1148/1149 (#1183) — TRIER ET FILTRER ──────────────────────────────
  #
  # Le contrôleur ne compose plus la requête : il la DEMANDE
  # (`BuilderRequestQuery`), parce que l'API doit répondre la même chose aux
  # mêmes paramètres. Ici il ne reste que ce qui est propre à l'écran — le
  # vocabulaire des sélecteurs (types présents, écrans présents, tags du hub
  # produit), qui n'a aucun sens dans une réponse JSON.
  def index
    @query = lentille(params)
    @requests = @query.recordings
    @count = @query.count
    @tags = tags_du_hub_produit
    @screens = ecrans_presents
  end

  def show
    @request = demande!(params[:id])
    @comments = @request.comments.includes(:creator, :recordable)
    @demande = @request.recordable
    # « Aussi demandé via » — les doublons absorbés, avec leur recording pour le
    # lien. Chargés ici plutôt que dans la vue : une vue qui interroge la base
    # est une vue qu'on ne peut pas mesurer.
    @duplicates = @demande.duplicates.includes(:recording).to_a
  end

  # ISC-1140/1144 — `?modal=1` rend le MÊME formulaire, habillé pour la modale
  # (sans en-tête de lentille) et enveloppé dans son Turbo Frame ; `?kind=` et
  # `?page=` viennent de la page de plantage et pré-remplissent ce qu'on sait
  # déjà d'un bug qu'on n'a pas eu à raconter.
  def new
    @request = BuilderRequest.new(kind: kind_demande, page_url: page_demandee)
    @page_screen = ecran_de_la_page(@request.page_url)
    return unless modal?

    render :modal_new, layout: false
  end

  def create
    saisie = saisie_permise
    demande = BuilderRequest.new(kind: saisie[:kind], **contexte_capture(saisie))
    recording = Recording.compose!(bucket: builder_project, creator: Current.user,
                                   recordable: demande, title: saisie[:title])
    demande.update!(body: saisie[:body].to_s)
    # Les deux gestes de la spine que tout recordable posé « à la main » doit
    # faire — les mêmes que l'API (`Api::V1::RecordingsController#create`) :
    # l'auteur SUIT sa demande (c'est ainsi qu'il apprendra qu'on lui répond) et
    # la naissance entre dans l'activité.
    recording.subscribe!(Current.user)
    recording.record_event!(actor: Current.user, action: "created")

    @request = recording
    return render :captured, layout: false if modal?

    redirect_to builder_request_path(recording), notice: t("builder.flash.created")
  rescue ActiveRecord::RecordInvalid => e
    @request = demande
    @errors = e.record.errors.full_messages
    return render :modal_new, layout: false, status: :unprocessable_content if modal?

    render :new, status: :unprocessable_content
  end

  def edit
    @request = demande!(params[:id])
    # Le refus REDIRIGE ; Rails saute alors le rendu par défaut. Pas de `return`
    # à écrire — il serait redondant, et rubocop a raison de le dire.
    refuser_si_non_editable(@request)
  end

  def update
    @request = demande!(params[:id])
    return if refuser_si_non_editable(@request)

    # La garde d'écriture vit AU MODÈLE (`BuilderRequest#update_by!`) : l'API
    # emprunte la même, et un PATCH forgé bute au même endroit qu'un clic.
    @request.recordable.update_by!(Current.user, saisie_permise.slice(:title, :body))
    @request.record_event!(actor: Current.user, action: "updated")
    redirect_to builder_request_path(@request), notice: t("builder.flash.updated")
  rescue BuilderRequest::NotEditable
    redirect_to builder_request_path(@request), alert: t("builder.flash.not_editable")
  rescue ActiveRecord::RecordInvalid => e
    @errors = e.record.errors.full_messages
    render :edit, status: :unprocessable_content
  end

  # ISC-1143 — « Ça ressemble à… ». Répond TOUJOURS 200 avec le fragment, même
  # vide : le contrôleur Stimulus remplace le contenu sans avoir à distinguer
  # « rien trouvé » de « rien demandé », et la liste se vide donc toute seule.
  # ISC-1151 (#1183) — le MÊME endpoint sert la modale de fusion (`pick=1`, une
  # ligne = un choix) et le champ titre du dépôt. Un second moteur de
  # ressemblance aurait proposé d'autres résultats aux mêmes mots, et personne
  # n'aurait su lequel croire. `except` écarte la demande qu'on est en train de
  # fusionner : se proposer soi-même comme maîtresse n'a aucun sens.
  def similar
    render partial: "builder/requests/similar", layout: false,
           locals: { demandes: demandes_similaires(params[:q], except: params[:except]),
                     pick: params[:pick].present? }
  end

  private

  # ISC-1143 / ISC-1168 — LE MOTEUR DE RESSEMBLANCE VIT AU MODÈLE
  # (`BuilderRequest.similar_in`), parce qu'il a maintenant TROIS portes : le
  # champ titre du dépôt, la modale de fusion, et Nova au moment du triage
  # (#1185). Un second moteur écrit pour l'une d'elles aurait proposé d'autres
  # résultats aux mêmes mots, et personne n'aurait su lequel croire.

  # Les demandes du projet builder, vues à travers la spine (donc la corbeille,
  # l'isolation et l'exception d'accès s'appliquent sans être réécrites ici).
  def demandes_visibles
    visible_recordings.active
                      .where(recordable_type: "BuilderRequest", bucket_id: builder_project.id)
  end

  # La lentille, telle que l'écran ET l'API la lisent (`BuilderRequestQuery`).
  def lentille(parametres)
    BuilderRequestQuery.new(scope: demandes_visibles, params: parametres,
                            user: Current.user, builder: can_build?)
  end

  # Le vocabulaire du sélecteur de tags : ceux du hub produit QUI SERVENT, avec
  # leur nombre de demandes. Un tag posé puis retiré partout n'encombre pas la
  # barre — mais il reste dans `/builder/tags`, où on le renomme ou le supprime.
  def tags_du_hub_produit
    Tag.where(hub_id: Hub.product!.id)
       .joins(:builder_request_tags).group("tags.id").order("tags.name")
       .count("builder_request_tags.id")
  end

  # Les écrans RÉELLEMENT rencontrés, pas les 178 noms possibles : un sélecteur
  # de 178 lignes dont 170 ne rendent rien n'aide personne à trier.
  def ecrans_presents
    BuilderRequest.where.not(screen: nil).distinct.order(:screen).pluck(:screen)
  end

  # ISC-1143 — les demandes proches d'un titre en train de s'écrire. La portée
  # est CELLE DE LA PERSONNE (`demandes_visibles`) ; ce qui ressemble à quoi est
  # décidé par le modèle.
  def demandes_similaires(requete, except: nil)
    BuilderRequest.similar_in(demandes_visibles.includes(:creator, :recordable),
                              requete, except: except)
  end

  def demande!(id) = visible_recording!("BuilderRequest", id)

  def modal? = params[:modal].present?
  helper_method :modal?

  # Le TYPE ne se change pas après coup : il oriente le triage et les tags
  # (B3/B5), et le rebattre après discussion ferait mentir ce sur quoi les
  # autres se sont prononcés. Il se choisit une fois, au dépôt.
  #
  # Le CONTEXTE entre ici parce qu'il est posé par le navigateur (la page réelle
  # après navigation Turbo, la route et la lentille lues sur le DOM, la taille
  # de la fenêtre) ; `user_agent` et `origin_hub` n'y sont pas, eux, parce que le
  # serveur les sait mieux que le client ne pourrait les déclarer.
  def saisie_permise
    params.require(:builder_request)
          .permit(:kind, :title, :body, :page_url, :route, :interface, :viewport)
          .to_h.symbolize_keys
  end

  # ISC-1141 — ce qu'on capte sans rien demander. La moitié cliente est une
  # DÉCLARATION (on la nettoie), la moitié serveur est un CONSTAT.
  def contexte_capture(saisie)
    route = saisie[:route].to_s.presence
    {
      page_url: page_du_domaine(saisie[:page_url]),
      route: route,
      screen: (BuilderScreen.label(route) if route),
      interface: saisie[:interface].to_s.presence,
      viewport: viewport_valide(saisie[:viewport]),
      user_agent: request.user_agent,
      origin_hub: Current.hub
    }
  end

  # ISC-1144 — `?kind=` de la page de plantage. Une valeur hors liste n'est pas
  # une erreur à montrer : c'est un paramètre d'URL que n'importe qui peut
  # écrire, et le défaut « bug » reste vrai dans tous les cas.
  def kind_demande
    voulu = params[:kind].to_s
    BuilderRequest::KINDS.include?(voulu) ? voulu : BuilderRequest::KINDS.first
  end

  def page_demandee = page_du_domaine(params[:page])

  # « Page concernée : Projets › fiche » — le nom de l'écran, déduit du CHEMIN
  # de l'URL reçue. Nil dès que la reconnaissance échoue : un lien vers un écran
  # qui n'existe plus ne doit pas empêcher de signaler le plantage.
  def ecran_de_la_page(url)
    return nil if url.blank?

    route = BuilderScreen.route_for_path(URI.parse(url).path)
    BuilderScreen.label(route) if route
  rescue URI::InvalidURIError
    nil
  end

  # LA PAGE VIENT DU CLIENT, DONC ELLE SE VÉRIFIE. Un `?page=https://ailleurs`
  # posé dans un lien ferait de la fiche d'une demande un tremplin vers un site
  # tiers, cliquable et présenté comme « la page concernée ». On ne garde que ce
  # qui est chez nous — et l'on ne fabrique pas d'erreur pour autant : une URL
  # étrangère est simplement ignorée, comme si elle n'avait pas été donnée.
  def page_du_domaine(url)
    brute = url.to_s.strip
    return nil if brute.blank?

    uri = URI.parse(brute)
    return nil unless uri.host.nil? || uri.host.casecmp?(request.host)

    brute
  rescue URI::InvalidURIError
    nil
  end

  # « 1440×900 » et rien d'autre — le champ est en base, il ne sert qu'à être
  # affiché, et une chaîne libre venue du client y entrerait telle quelle.
  def viewport_valide(valeur)
    texte = valeur.to_s.strip
    texte.match?(/\A\d{1,5}×\d{1,5}\z/) ? texte : nil
  end

  def refuser_si_non_editable(recording)
    return false if recording.recordable.editable_by?(Current.user)

    redirect_to builder_request_path(recording), alert: t("builder.flash.not_editable")
    true
  end
end
