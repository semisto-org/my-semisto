# ISC-918→924 (#1045) — L'ÉQUIPE ENTRE DANS TERRANOVA.
#
# Michael présente Terranova au reste de l'équipe Semisto le 4 septembre 2026.
# Les comptes existent, leurs avatars sont posés, mais personne ne connaît son
# mot de passe (aléatoire à l'invitation) et l'email d'invitation est muet ce
# jour-là (`User::QUIET_EMAIL_UNTIL`). Cet écran est le pont d'un après-midi :
# chacun clique sur son nom, confirme que c'est bien lui, pose son mot de passe,
# voit SES projets, découvre trois fonctions, et arrive chez lui.
#
# Il n'existe QUE quand un hub l'allume (`WelcomeScreen`) — c'est l'interrupteur
# qui est la fonction. Le 5 septembre, l'invitation par email reprend son rôle et
# l'écran s'éteint d'un clic.
#
# LA GARDE COURT AVANT TOUT : `require_welcome_screen` est le premier
# `before_action` du contrôleur, et il lève `RecordNotFound` — donc 404 plat,
# jamais une page vide ni un message qui annoncerait l'existence de l'écran.
class WelcomeController < ApplicationController
  # Les trois écrans de découverte, dans l'ordre voulu (ISC-923).
  ETAPES = %w[nova tools meeting].freeze

  # Les trois premières portes sont publiques : on n'a pas encore de mot de
  # passe, donc pas de session. Le reste du parcours suppose la session ouverte
  # par `create_password` et retombe sur `/session/new` sans elle.
  allow_unauthenticated_access only: %i[index confirm identify password create_password]

  # Poser un mot de passe est une écriture non authentifiée : elle est bornée,
  # comme `sessions#create` et `passwords#create` le sont déjà. Le plafond est
  # généreux — une salle de huit personnes derrière la même IP publique ne doit
  # pas se faire fermer la porte au nez.
  rate_limit to: 30, within: 3.minutes, only: :create_password,
             with: -> { redirect_to welcome_path, alert: t("welcome.errors.retry_later") }

  before_action :require_welcome_screen
  layout "welcome"

  # La liste — qui n'a jamais rejoint, dans le hub qui a allumé.
  def index
    hubs = WelcomeScreen.enabled_hubs.order(:name).to_a
    # Périmètre #1045 : « si plusieurs hubs avaient le réglage allumé, un simple
    # écran de choix suffit (cas qui n'existe pas aujourd'hui) ».
    if hubs.size > 1 && params[:hub].blank?
      @hubs = hubs
      return render :hubs
    end

    @hub = params[:hub].present? ? hubs.find { |h| h.slug == params[:hub] } : hubs.first
    raise ActiveRecord::RecordNotFound unless @hub

    Current.hub = @hub
    @people = WelcomeScreen.pending(@hub).to_a
  end

  # ISC-920 — l'écran de confirmation, entre le clic et le mot de passe. Sans
  # lui, un doigt qui glisse d'une ligne pose un mot de passe sur le compte du
  # voisin : dans une salle de huit personnes le risque n'est pas l'usurpation,
  # c'est la méprise — et elle a la même conséquence.
  def confirm
    @person = personne_en_attente!(params[:id])
    @hub = WelcomeScreen.hub_for(@person)
  end

  # « Oui, c'est bien moi » — le SEUL chemin qui ouvre le formulaire. Le jeton
  # vit en session : un accès direct à `/welcome/password` sans lui est refusé.
  def identify
    @person = personne_en_attente!(params[:id])
    session[:welcome_user_id] = @person.id
    redirect_to welcome_password_path
  end

  def password
    @person = personne_confirmee!
  end

  # ISC-921 — poser son mot de passe OUVRE LA SESSION. Le compte existe déjà ;
  # on remplace le mot de passe aléatoire et on connecte, sans repasser par
  # `/session/new` (y renvoyer huit personnes qui viennent de choisir un mot de
  # passe serait leur demander de le retaper aussitôt).
  def create_password
    @person = personne_confirmee!

    if @person.update(params.permit(:password, :password_confirmation))
      session.delete(:welcome_user_id)
      start_new_session_for @person
      # `record_seen!` ICI et pas au prochain `before_action` : le critère dit
      # « après validation, `last_seen_at` est posé — donc elle a quitté la
      # liste ». On le pose donc dans la requête qui valide.
      @person.record_seen!
      # Le parcours continue DANS le hub qui l'a accueilli : `Tenancy` lit
      # `session[:hub_id]`, et sans ce repère un futur multi-hub atterrirait
      # dans le premier hub venu.
      session[:hub_id] = WelcomeScreen.hub_for(@person)&.id
      redirect_to welcome_projects_path
    else
      flash.now[:alert] = t("welcome.password.error")
      render :password, status: :unprocessable_entity
    end
  end

  # ISC-922 — SES projets, pas un exemple. Deux personnes voient deux listes.
  def projects
    @person = Current.user
    # `accessible_to` porte la règle d'accès de toute l'app (ISC-444) ; on la
    # borne aux projets qu'on ouvre vraiment — actifs, pas des gabarits — comme
    # le fait l'accueil, pour que la promesse tienne au clic.
    @projects = Project.accessible_to(Current.user, current_hub)
                       .active.where(is_template: false)
                       .includes(:pole).order(:name).to_a
  end

  # ISC-923 — trois écrans nourris du réel. Aucune capture figée : le dépôt a
  # déplacé la barre latérale, les outils et le fil d'activité le 2 septembre,
  # une image d'aujourd'hui mentirait dans trois semaines. Chaque écran
  # interroge donc la base du hub au moment où il se rend.
  def discover
    @step = params[:step].to_s
    raise ActiveRecord::RecordNotFound unless ETAPES.include?(@step)

    @position = ETAPES.index(@step)
    suivante = ETAPES[@position + 1]
    @next_path = suivante ? welcome_discover_path(suivante) : nil

    case @step
    when "nova"    then charger_nova
    when "tools"   then charger_outils
    when "meeting" then charger_reunions
    end
  end

  # La fin du parcours — par les trois écrans ou par « Passer », c'est le même
  # endroit (ISC-923) et la même fête (ISC-924).
  #
  # LE DRAPEAU N'EST PAS UN FLASH, ET C'EST MESURÉ. « Passer » et « C'est
  # parti ! » sont des `button_to` : Turbo poste, puis SUIT la redirection avec
  # l'en-tête turbo-stream. Le serveur sert alors l'accueil une PREMIÈRE fois
  # (`Processing by ProjectsController#index as TURBO_STREAM`) — réponse que
  # Turbo jette, parce qu'elle est du HTML complet — puis Turbo refait une
  # visite normale (`as HTML`), qui est celle que la personne voit.
  #
  # Un flash est consommé par la première de ces deux requêtes. La fête serait
  # donc rendue dans une réponse jetée, et l'écran que la personne regarde
  # n'aurait rien : PERSONNE ne verrait la fête en production. Le drapeau vit
  # donc en session, et c'est le rendu HTML — le seul qui s'affiche — qui le
  # consomme (voir `ProjectsController#index`).
  def finish
    session[:welcome_celebration] = true
    redirect_to root_path
  end

  private

  def require_welcome_screen
    raise ActiveRecord::RecordNotFound unless WelcomeScreen.enabled_hubs.exists?
  end

  # Une personne n'est joignable par cet écran QUE si elle y figurerait : le
  # même filtre que la liste, appliqué à l'unité. Un id d'admin déjà connecté,
  # de Nova ou d'un autre hub lève `RecordNotFound`.
  def personne_en_attente!(id)
    WelcomeScreen.pending_anywhere.find(id)
  end

  # Le formulaire de mot de passe n'est atteignable que par la confirmation
  # (ISC-920) : sans le jeton de session, 404 — et le jeton lui-même est
  # re-validé contre la liste, pour qu'une session traînante ne rouvre pas la
  # porte sur un compte devenu actif entre-temps.
  def personne_confirmee!
    id = session[:welcome_user_id]
    raise ActiveRecord::RecordNotFound if id.blank?

    personne_en_attente!(id)
  end

  def charger_nova
    @nova = User.nova
    # Ce que Nova sait DANS CE HUB — les savoirs écrits par l'équipe (ISC-618),
    # pas une liste de promesses.
    @nova_skills = NovaSkill.savoirs.enabled.where(hub_id: [ current_hub&.id, nil ]).order(:title).limit(6).to_a
    @nova_projects = Project.accessible_to(Current.user, current_hub).active.where(is_template: false).count
  end

  def charger_outils
    # Un VRAI projet de cette personne : celui qui porte le plus d'outils, à
    # défaut le QG du hub. On montre son dock tel qu'il est, avec les noms que
    # le hub a choisis (`Hub#tool_name_for`) et sans les outils qu'il a éteints
    # (`Tool.visible`).
    candidats = Project.accessible_to(Current.user, current_hub).active.where(is_template: false)
                       .includes(:tools).order(:name).to_a
    @project = candidats.max_by { |p| p.tools.select { |t| t.shown?(current_hub) }.size } || current_hub&.hq_project
    @tools = @project ? @project.tools.select { |t| t.shown?(current_hub) }.sort_by { |t| [ t.position || 0, t.id ] } : []
  end

  def charger_reunions
    # Les types de réunion RÉELS du hub : « Semisto Day » et ses sœurs, ou rien
    # — et alors l'écran le dit plutôt que d'inventer un exemple.
    @meeting_types = current_hub ? current_hub.meeting_types.order(:name).limit(6).to_a : []
  end
end
