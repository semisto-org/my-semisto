# Refonte, étape 3 — LES SECTIONS DE LA BARRE, CALCULÉES DEPUIS LES DROITS
# EXISTANTS. Rien de neuf à attribuer : l'adhésion, le portage d'un jardin, le
# rôle de formateur, l'appartenance à un hub et les `InterfaceGrant` disent déjà
# tout. Une section sans entrée ne s'affiche pas ; une app sans droit n'est ni
# affichée ni grisée (même règle que le sélecteur, `Interface.accessible_for`).
#
# Les écrans de travail s'ouvrent dans leur mise en page actuelle : la barre ne
# fait que les rassembler. Les déplacer dans le cadre, c'est l'étape 5.
module Cadre
  class Navigation
    Section = Data.define(:key, :entrees)
    Entree  = Data.define(:key, :libelle, :chemin, :couleur, :icone, :prefixes) do
      # Un préfixe qui finit par « / » se lit EXACT (une racine : « / », « /my/ ») ;
      # les autres couvrent aussi leurs sous-pages.
      def active?(current)
        prefixes.any? do |p|
          if p.end_with?("/")
            current == p || current == p.chomp("/")
          else
            current == p || current.start_with?("#{p}/")
          end
        end
      end
    end

    # Couleurs des pôles (identité My Semisto, `my_semisto.css`) : l'accent de
    # chaque section, comme dans la barre du portail.
    #
    # Redesign 2026-10-24 : la couleur de section SIGNE (le carré du libellé,
    # l'entrée active), elle ne peint plus les icônes au repos. Le vert ne
    # reste qu'à « Mon espace » ; Outils prend l'encre lisible du pôle design.
    COULEURS = {
      espace: "#2D6A4F", travail: "#5B5781", academy: "#B01A19",
      tableaux: "#B01A19", gestion: "#234766", outils: "#5c6600"
    }.freeze

    # 2026-10-28 (Michael) — « Réseau » (`/network/hubs`) quitte la barre : il
    # s'ouvre depuis Adminland, où vit déjà ce qui traverse les hubs.
    GESTION = %w[financio administratio contacto].freeze
    # 2026-10-27 (Michael) — « Design Morning » (Conceptio) quitte « Outils »
    # pour « Tableaux de bord », à côté de l'Academy.
    TABLEAUX = %w[academio conceptio].freeze
    OUTILS   = %w[planto].freeze

    # 2026-10-28 (Michael : « par cohérence entre l'usage pro et l'usage
    # membre, c'est mieux d'avoir deux contenus de sidebar ») — DEUX MODES.
    # `:membre` : l'espace membre, titré « My Semisto », rendu sur les pages du
    # portail. `:hub` : le travail (projets, lentilles, outils, gestion), titré
    # « Semisto Hub », rendu sur les pages de l'app. Le mode suit la page : la
    # barre ne montre jamais les entrées d'un monde sur une page de l'autre.
    MODES = %i[membre hub].freeze

    # `portail` : sous-chemin du portail → adresse (`CadreHelper#cadre_portail`).
    def initialize(user:, member:, hub:, portail:, mode: :hub)
      @user, @member, @hub, @portail = user, member, hub, portail
      @mode = MODES.include?(mode) ? mode : :hub
    end

    attr_reader :mode

    # Le logo et le titre mènent à l'accueil du mode : celui de My Semisto (la
    # racine du portail) ou celui du hub (la page des projets). Ils remplacent
    # les entrées « Accueil » et « Projets ».
    def accueil(for_whom = mode)
      for_whom == :membre ? @portail.call("/") : routes.root_path
    end

    def titre(for_whom = mode) = "cadre.titres.#{for_whom}"

    # L'interrupteur « Membre / Hub » : seulement pour qui a les deux mondes,
    # un compte dans un hub ET un espace membre. Un membre sans compte n'a que
    # le portail, et sa barre à lui (`my_semisto/shared/_sidebar`).
    def interrupteur? = equipe? && member&.portal_reachable? == true

    # L'infobulle de chaque côté de l'interrupteur. 2026-10-28 (Michael) — le
    # côté hub porte le nom du hub courant (« Semisto Wallonie »).
    def aide(for_whom)
      return I18n.t("cadre.interrupteur.membre_aide") if for_whom == :membre
      hub&.name.presence || I18n.t("cadre.interrupteur.hub_aide")
    end

    # Vitesse (2026-10-19) — calculées UNE fois par page. Le cadre se rend deux
    # fois (la barre du grand écran et le tiroir du téléphone), et chaque rendu
    # refaisait toutes les questions — adhésion, formateur, portefeuille Semos,
    # designs, droits d'app — soit une vingtaine de requêtes par page. Les droits
    # d'app eux-mêmes se lisent en une requête (`interface_grants` chargés, que
    # `User#granted?` lit alors en mémoire) au lieu d'une par app.
    def sections
      @sections ||= begin
        if mode == :membre
          [ Section.new(:espace, espace) ]
        else
          user&.interface_grants&.load
          # 2026-10-28 (Michael) — « Gestion » (Finances, Administratif,
          # Contacts) remonte sous l'Academy et Design Morning, avant « Outils ».
          [
            Section.new(:travail,  travail),
            Section.new(:tableaux, apps(TABLEAUX, :tableaux)),
            Section.new(:gestion,  apps(GESTION, :gestion)),
            Section.new(:outils,   apps(OUTILS, :outils) + outils_equipe)
          ]
        end.reject { |s| s.entrees.empty? }
      end
    end

    # 2026-10-28 (Michael : « une section à part, importante ») — le
    # portefeuille Semos, dans le pied de la barre de l'espace membre, au-dessus
    # de la photo de profil : il mène à « Mes Semos » et montre le solde.
    # `balance_cents` est `nil` tant que le portefeuille n'est pas activé.
    SemosWallet = Data.define(:path, :balance_cents)

    def semos_wallet
      return @semos_wallet if defined?(@semos_wallet)
      @semos_wallet =
        if mode == :membre && member&.portal_reachable? && member.asbl_member? && ::Semos::Wallet.hub_for(member).present?
          SemosWallet.new(@portail.call("/semos"), SemosAccount.wallet_of(member)&.balance_cents)
        end
    end

    private

    attr_reader :user, :member, :hub

    def routes = Rails.application.routes.url_helpers

    def espace
      return [] unless member&.portal_reachable?
      the_member = member.asbl_member?
      # 2026-10-28 — plus d'entrée « Accueil » : le logo y mène.
      [
        (portail_entree(:directory, "/directory", "my_semisto.nav.directory") if the_member),
        # 2026-10-28 (Michael) — « Mes formations » est l'espace des participant·es ;
        # le formateur a le sien, l'Espace formateur, et ne garde « Mes
        # formations » que s'il y a aussi une inscription.
        (portail_entree(:academy, "/academy", "my_semisto.nav.academy") if the_member && formations?),
        (portail_entree(:trainer, "/trainer", "my_semisto.nav.trainer") if the_member && formateur?),
        # 2026-10-23 — les carnets écrits par des membres, à télécharger.
        (portail_entree(:carnets, "/notebooks", "my_semisto.nav.carnets") if the_member),
        # 2026-10-28 — la marketplace des membres.
        (portail_entree(:marketplace, "/marketplace", "my_semisto.nav.marketplace") if the_member),
        # 2026-11-03 — les missions bénévoles des Food Forest Heroes.
        (portail_entree(:missions, "/missions", "my_semisto.nav.missions") if the_member),
        (portail_entree(:experience, "/experience", "my_semisto.nav.experience") if the_member && ExperienceTrainer.for_member(member).exists?),
        # 2026-10-28 (Michael) — « Mes Semos » quitte la liste : le solde vit
        # dans le pied, à côté de la photo de profil (`#semos_wallet`).
        # Étape 8 — la base végétale est gelée (`Plant::Gel`) : elle quitte la
        # barre, son adresse reste.
        (portail_entree(:design, "/designs", "my_semisto.nav.design") if MySemisto::AccessibleDesigns.for(member).any?)
        # 2026-10-27 — « Mon adhésion » est devenue un onglet de « Mon profil ».
      ].compact
    end

    def travail
      return [] unless equipe?
      c = COULEURS[:travail]
      # 2026-10-28 (Michael) — ni « Projets » (le logo y mène) ni « Mes heures »
      # (la My Bar pointe et ouvre les heures). 2026-10-27 — la Messagerie n'a
      # plus d'entrée : la My Bar l'ouvre.
      [
        # 2026-12 : l'Agenda est en React (`/app/agenda`) ; `/calendar` (la page v1 gardée sur `?ancienne=1`) garde l'entrée allumée.
        Entree.new(:agenda, "cadre.entrees.agenda", "/app/agenda", c, :agenda, [ "/app/agenda", routes.calendar_path ]),
        # 2026-12 : l'essentiel est en React (`/app/activity`) ; `/activity` (fil
        # complet compris) garde l'entrée allumée.
        Entree.new(:activite, "cadre.entrees.activite", "/app/activity", c, :activite, [ "/app/activity", routes.activity_path ]),
        # 2026-10-24 — le Playbook de Semisto : vision, opérationnel, gouvernance.
        # 2026-12 — en React (`/app/playbook`) ; ses formulaires v1 restants
        # (`/playbook/…/edit`) gardent l'entrée allumée.
        Entree.new(:playbook, "cadre.entrees.playbook", "/app/playbook", c, :playbook, [ "/app/playbook", routes.playbook_path ])
      ]
    end

    # 2026-10-27 — les Sondages, nés dans l'Academy, servent à toute l'équipe
    # (Michael) : une entrée d'« Outils » sans droit d'app à porter.
    # 2026-10-28 (Michael) — l'entrée mène à « Outils d'équipe », dont les
    # Sondages sont une sous-page. 2026-12 : la page et ses sous-pages sont en
    # React (`/app/tools`) ; l'entrée y mène directement.
    def outils_equipe
      return [] unless equipe?
      path = "/app/tools"
      [ Entree.new(:outils_equipe, "cadre.entrees.outils_equipe", path, COULEURS[:outils], :outils_equipe, [ path ]) ]
    end

    # Une app gelée (`Interface::FROZEN_SHELLS`) quitte la barre comme elle a
    # quitté le sélecteur ; son adresse directe l'ouvre toujours.
    def apps(keys, section)
      (keys - Interface::FROZEN_SHELLS).select { |k| accessible?(k) }.map { |k| app_entree(k, section) }
    end

    def app_entree(key, section)
      path = Interface.path(key)
      Entree.new(key.to_sym, "interface.#{key}", path, COULEURS[section], key.to_sym, [ path ])
    end

    def portail_entree(key, sub, label)
      path = @portail.call(sub)
      prefix = path
      color = MySemistoHelper::MY_SEMISTO_NAV.find { |i| i[:key] == key }&.dig(:color) || COULEURS[:espace]
      Entree.new(key, label, path, color, key, [ prefix ])
    end

    def formateur?
      return @formateur if defined?(@formateur)
      @formateur = MySemisto::TrainerActivities.for(member).any?
    end

    def formations?
      !formateur? || MySemisto::AccessibleActivities.for(member).beyond_training_any?
    end

    def equipe?
      return @equipe if defined?(@equipe)
      @equipe = user.present? && user.memberships.exists?
    end

    # Les droits « par hub » se lisent contre le hub courant ; dans le portail,
    # qui n'en a pas, contre celui que la session de l'app retient.
    def accessible?(key)
      return false unless user
      Current.set(hub: hub || Current.hub) { Interface.accessible?(key, user) }
    end
  end
end
