module MySemisto
  # ISC-210.5 — base DÉDIÉE du portail membre. N'hérite PAS d'ApplicationController
  # (qui embarque l'auth User + le tenancy hub) : le portail est un sujet et une
  # session totalement séparés. Hérite directement d'ActionController::Base pour la
  # protection CSRF, mais résout son sujet depuis un cookie signé PROPRE
  # (`my_semisto_session`) — jamais le cookie de session de l'app. Réciproquement,
  # l'API interne et les contrôleurs internes ne lisent JAMAIS ce cookie.
  class BaseController < ActionController::Base
    include MySemistoRouting
    include MySemistoSessionCookies
    include RedirigeVersReact

    protect_from_forgery with: :exception
    layout "my_semisto"

    # #1179 (ISC-1123) — l'étranglement de la fraîcheur. Une écriture par requête
    # sur CHAQUE page du portail serait une régression de perf pour une donnée
    # qu'on lit à la journée : au-delà d'une heure, la visite est la même visite.
    FRAICHEUR_VISITE     = 1.hour

    before_action :set_current_member
    before_action :require_member!
    around_action :switch_member_locale

    helper_method :current_member

    private

    # Résout le membre depuis le cookie signé dédié. Aucun fallback vers Current.user :
    # une session User (cookie app) ne donne JAMAIS accès au portail.
    def set_current_member
      id = cookies.signed[SESSION_COOKIE]
      Current.member = Member.find_by(id: id) if id.present?
      marquer_la_visite!
    end

    # #1179 (ISC-1123) — LA DERNIÈRE VISITE, ET NON LA DERNIÈRE AUTHENTIFICATION.
    #
    # Ici et pas dans `sign_in_member` : la session dure 30 jours, si bien qu'une
    # date posée au seul login resterait figée pendant qu'on utilise le portail
    # tous les jours. Elle répondrait « quand s'est-il authentifié » quand la
    # question posée par l'écran des porteurs est « ce porteur se sert-il de My
    # Semisto ». D'où le mot « vu ici » partout, et jamais « connecté ».
    #
    # JAMAIS PENDANT UNE PRISE D'IDENTITÉ. Un admin qui ouvre le portail au nom
    # de quelqu'un ne doit pas fabriquer une visite qui n'a pas eu lieu — sinon
    # la donnée ment exactement là où on la consulte.
    #
    # `update_column` : ni callback, ni validation, ni `updated_at`. Marquer une
    # visite n'est pas une modification de la fiche du membre.
    def marquer_la_visite!
      member = Current.member
      return if member.nil? || impersonating?
      return if member.last_seen_at.present? && member.last_seen_at > FRAICHEUR_VISITE.ago

      member.update_column(:last_seen_at, Time.current)
    end

    # Epic #355 (P6) — LE gate, droits LIVE : membre de l'ASBL = une adhésion dans
    # au moins un hub (`Member#asbl_member?`, décision verrouillée n°1). Remplace
    # l'opt-in `portal_enabled` (P.0). Membre sans adhésion → session coupée à la
    # requête suivante, SAUF impersonation admin (outil d'administration).
    # VAGUE DEVIS — deux portes, pas une : membre de l'ASBL, OU porteur d'un
    # projet design (`Member#portal_reachable?`). Sans la seconde, la page « Mon
    # jardin » et l'acceptation d'un devis par le porteur étaient inatteignables
    # pour un client — qui n'a aucune raison d'adhérer à l'association pour lire
    # le plan de son jardin. Les deux restent des liens EXPLICITES, posés à la
    # main et résolus live.
    def require_member!
      return redirect_to(entree_du_portail) unless Current.member
      return if impersonating? || Current.member.portal_reachable?

      sign_out_member
      redirect_to my_semisto_path("/login")
    end

    # VAGUE DEVIS — les écrans RÉSERVÉS AUX MEMBRES. Un porteur de jardin entre
    # au portail pour son jardin ; l'annuaire des membres, l'Academy, la
    # pépinière et la base botanique ne sont pas à lui. Retirer les entrées de
    # nav n'aurait rien gardé : une URL tapée à la main y menait quand même.
    def require_asbl_member!
      return if impersonating? || current_member&.asbl_member?
      redirect_to my_semisto_path("/designs"), alert: t("my_semisto.holder_only_area")
    end

    def current_member
      Current.member
    end

    # Refonte, étape 2 — LA CONNEXION UNIQUE. Sans session du portail, une
    # personne déjà connectée à Terranova passe par le pont (`MySemistoBridgesController`),
    # qui la reconnaît avec l'authentification de l'app et lui ouvre le portail.
    # Ce contrôleur ne lit que la PRÉSENCE du cookie de l'app pour choisir la
    # porte : il ne lui fait jamais confiance, c'est le pont qui vérifie.
    # Le pont ne vit que sous `/my` (le cookie de l'app n'atteint pas l'hôte dédié).
    def entree_du_portail
      return my_semisto_path("/login") unless cookies.signed[:session_id].present? && !on_dedicated_host?

      my_semisto_bridge_path(retour: request.fullpath)
    end

    def impersonating?
      cookies.signed[IMPERSONATION_COOKIE].present?
    end

    # Les pages du portail dont l'écran React existe y renvoient (`RedirectionReact`,
    # `redirige_vers_react`), sauf sur l'adresse dédiée du portail : l'app (/app)
    # n'y est pas servie, une redirection mènerait à une adresse qui n'existe pas.
    # La personne entre dans l'app par sa session du portail (`SpaController`).
    # Interface unique (2026-12-16) : une prise d'identité du portail y entre aussi.
    # La session du portail y passe alors AVANT celle de l'équipe de l'admin
    # (`SpaController#require_spa_session`, `Api::V1::BaseController#authenticate_api_token!`),
    # en lecture seule (`impersonation_refused`), avec le bandeau et « Quitter ».
    # `?ancienne=1` garde la page v1 servie (les bancs qui lisent encore son cadre).
    def redirection_react_possible? = !on_dedicated_host? && params[:ancienne].blank?

    # Les pages dont l'écran React porte tous les gestes de la v1 (photo de profil, mission) : même
    # renvoi, avec la sortie `?ancienne=1` qui garde la page v1 servie (les bancs qui la lisent,
    # une sonde de lentille), comme pour les écrans transverses du hub.
    def redirige_vers_react_sauf_ancienne(**retained)
      return false if params[:ancienne].present?

      redirige_vers_react(**retained)
    end

    # Locale du portail : choix du membre → défaut app. Indépendant du tenancy hub.
    def switch_member_locale(&action)
      locale = Current.member&.locale.presence || I18n.default_locale
      locale = I18n.default_locale unless I18n.available_locales.map(&:to_s).include?(locale.to_s)
      I18n.with_locale(locale, &action)
    end
  end
end
