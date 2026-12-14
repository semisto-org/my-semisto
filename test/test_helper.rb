ENV["RAILS_ENV"] ||= "test"
# Les fixtures d'image du banc sont volontairement tronquées (on forge des
# en-têtes JPEG pour tester la lecture de métadonnées). vips le signale sur
# stderr à chaque lecture — bruit pur, qui noie la sortie des tests. Doit être
# posé AVANT le chargement de la lib.
ENV["VIPS_WARNING"] ||= "0"
require_relative "../config/environment"
require "rails/test_help"
# Doit être chargé AVANT le premier `parallelize` ci-dessous : c'est lui qui
# enveloppe l'exécuteur pour que la suite annonce toujours son mode (#1083).
require_relative "test_helpers/parallelisme"
require_relative "test_helpers/session_test_helper"
require_relative "test_helpers/nurserio_test_helper"
require_relative "test_helpers/web_push_test_helper"
require_relative "test_helpers/conception_tool_test_helper"
require_relative "test_helpers/conceptio_prefs_test_helper"
require_relative "test_helpers/wcag_contrast_helper"
require_relative "test_helpers/word_import_test_helper"
require_relative "test_helpers/builder_github_test_helper"
require_relative "test_helpers/financio_test_helper"
require_relative "test_helpers/portail_en_banc_systeme"
require_relative "test_helpers/portail_sur_hote_dedie"

# ── #1191 — LE RAMASSAGE DES BASES DE TEST ORPHELINES ────────────────────────
#
# Pourquoi ICI et pas dans `bin/setup` ou `bin/system-tests` : c'est le seul
# point par lequel passent TOUTES les suites — `bin/rails test`, `bin/rails test
# <fichier>` et `bin/system-tests` (qui appelle l'un des deux). `bin/setup` ne
# tourne qu'à la création d'un répertoire de travail, c'est-à-dire au moment où
# l'on en CRÉE un de plus : le pire moment pour compter sur lui. Et c'est ici
# qu'on a la garantie d'être AVANT le fork des workers, donc de ne ramasser
# qu'une fois par run.
#
# Le coût sur le chemin normal est une lecture de `mtime` : au plus une passe
# par 24 h, machine entière. Rien n'est imprimé quand il n'y a rien à dire.
# Tout est décrit dans `lib/bases_de_test.rb`.
#
# #1236 — la passe retire aussi les WORKTREES d'agent terminés (propres,
# entièrement poussés, sans session en vol, inactifs depuis 12 h), sans quoi
# elle ne ramasse plus rien : c'est un worktree survivant à sa session qui
# protégeait les bases pour toujours. Règle complète et justification dans
# `lib/bases_de_test/worktrees.rb`.
#
# `TN_PURGE_BASES=0` coupe tout, mais c'est un réglage de DÉBOGAGE LOCAL : un
# agent nocturne ne doit pas le poser — il désarme la machine entière au lieu
# de ménager les autres agents. Il s'annonce à voix haute quand il est posé.
BasesDeTest.ramasser_si_besoin

# #1236 — le garde-fou d'espace, juste après la passe (donc en tenant compte de
# ce qu'elle vient de rendre) et bien avant la première assertion. Le 2026-09-15,
# une suite a tourné trente minutes avant de mourir en `PG::DiskFull` ; le prix
# n'était pas le disque plein, c'était de l'apprendre trop tard.
BasesDeTest.alerter_si_disque_plein

# 2026-10-28 — VIES (le n° de TVA remplit la fiche) ne sort jamais sur le réseau
# sous test : un formulaire de contact qui porte un numéro l'interroge au
# chargement. Par défaut il « ne répond pas » ; un test qui veut une réponse pose
# la sienne et remet celle-ci après.
VIES_SILENT = ->(_uri) { [ 503, "" ] }
ViesClient.default_http = VIES_SILENT

module ActiveSupport
  class TestCase
    # ── #1170 (ISC-1072) — POSER LE DÉCOR AU NOM DE QUI A LE DROIT ────────────
    #
    # Depuis le 2026-09-09, la garde `ProjectWriteGuarded` refuse toute écriture
    # sur un projet dont `Current.user` n'est pas membre — y compris depuis un
    # montage de test. Plusieurs bancs construisent, en étant connectés en
    # lecteur, un projet « fermé » dont ils ne sont justement pas membres : c'est
    # le décor de leur question, pas une écriture de la personne connectée. Ce
    # bloc dit au nom de QUI le décor est posé.
    #
    # Ce n'est pas un contournement de la garde : c'est l'acteur réel, écrit.
    def ecrire_en_tant_que(user)
      ancien = Current.user
      Current.user = user
      yield
    ensure
      Current.user = ancien
    end

    # Run tests in parallel with specified workers.
    # Le nombre effectif, sa raison et le fichier qui l'a fixé sont IMPRIMÉS au
    # démarrage du run — voir `test_helpers/parallelisme.rb` (#1083).
    parallelize(workers: :number_of_processors)

    # ── #1042 (ISC-914) — CHAQUE WORKER SUR SA PROPRE BASE, VÉRIFIÉ ────────────
    #
    # Rails crée une base par worker (`<base>_0`, `<base>_1`, …) dans un
    # `after_fork_hook` d'ActiveRecord. Quand ça marche, on ne le voit pas ;
    # quand ça ne marche pas, on ne le voit pas non plus — on voit des
    # interblocages PostgreSQL et des violations de clé étrangère attribués au
    # code testé. C'est exactement ce qui a été soupçonné dans un worktree, et ce
    # qui a coûté une enquête entière.
    #
    # Le silence est le problème. Ce garde le rompt : si un worker se retrouve
    # sur la base MÈRE (donc partagée avec ses frères), il le DIT, et le banc
    # `parallel_worker_databases` rougit. Il ne corrige rien — il rend
    # l'invariant OBSERVABLE, ce qui est la seule façon de ne pas re-payer
    # l'enquête.
    #
    # Mesure du 2026-09-02 dans un worktree secondaire : les trois bases de
    # worker existent bien (`…_0`, `…_1`, `…_2`), le garde ne se déclenche pas.
    # La condition qui laisse tout le banc sur une base unique n'est pas le
    # worktree, c'est le SEUIL de parallélisation (50 tests) : sous ce nombre,
    # Rails ne forke pas du tout et le processus unique travaille sur la base
    # mère — ce qui est correct, tant qu'une seule suite tourne par répertoire.
    #
    #   TN_TRACE_BASES=1 bin/system-tests    # dit quelle base a chaque worker
    # On ne LÈVE pas ici : une exception dans le hook d'après-fork tue le worker
    # et laisse le serveur DRb attendre un client qui ne reviendra pas — le banc
    # se fige au lieu de parler. On note donc l'observation, et c'est
    # `test/parallel_worker_databases_test.rb` qui la juge, comme un test.
    BASE_DU_WORKER = {}
    parallelize_setup do |worker|
      base = ActiveRecord::Base.connection_db_config.database
      BASE_DU_WORKER[:numero] = worker
      BASE_DU_WORKER[:base] = base
      warn "[bases] worker #{worker} → #{base}" if ENV["TN_TRACE_BASES"]
      next if base.end_with?("_#{worker}")

      warn "\n!! worker #{worker} sur #{base} — ce n'est pas SA base. " \
           "Tous les workers écrivent au même endroit (voir #1042).\n"
    end

    # Setup all fixtures in test/fixtures/*.yml for all tests in alphabetical order.
    fixtures :all

    include ConceptionToolTestHelper
    include ConceptioPrefsTestHelper

    # Add more helper methods to be used by all tests here...

    # Remplace temporairement une méthode de classe/module (minitest/mock a quitté le
    # cœur de Minitest 6). `impl` est un callable ; la méthode d'origine est restaurée.
    #   stub_singleton(Stripe::Checkout::Session, :create, ->(params) { fake }) { ... }
    def stub_singleton(target, name, impl)
      original = target.method(name)
      target.singleton_class.send(:define_method, name) { |*args, **kwargs, &blk| impl.call(*args, **kwargs, &blk) }
      yield
    ensure
      target.singleton_class.send(:define_method, name, original)
    end

    # ISC-372 — depuis que les scopes d'un jeton sont intersectés avec les droits de
    # son porteur, un test qui émet un jeton de lentille doit donner à son
    # utilisateur le grant que la vraie vie exigerait. Sans ça le jeton est inerte —
    # ce qui est le comportement voulu, pas un bug du test.
    # `planto` est une interface GLOBALE : son grant se pose sans hub.
    def grant!(user, interface, hub: nil)
      key = interface.to_s
      global = InterfaceGrant::GLOBAL_INTERFACES.include?(key)
      InterfaceGrant.find_or_create_by!(user: user, interface: key, hub: global ? nil : hub) do |grant|
        grant.source_hub = hub if global
      end
    end

    # Les pages v1 d'un message, d'un document, d'un fichier, d'une carte, d'une colonne, d'un lien
    # cloud, d'un transfert, d'une rétrospective, de la colline et des modèles de liste redirigent vers
    # l'app React (`RedirectionReact`), SAUF pour une session Academy, dont les écrans React sont clés
    # par la session : sa page v1 reste servie. Un test qui mesure le contenu d'une de ces pages v1
    # (le fil, les •••, les formulaires) la mesure donc dans une session Academy dont `user` est membre.
    #
    #   session = session_academy!(hub: @hub, user: @user)
    #   board = session.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    def session_academy!(hub:, user:, name: "Session de test")
      Project.create!(hub: hub, name: name, kind: "academy", creator: user).tap do |session|
        session.project_memberships.create!(user: user)
      end
    end

    # ── #1141 — se placer dans le monde où un type d'outil est MONTRÉ ──────────
    #
    # `Tool::HIDDEN_KINDS` masque `questionnaire` à l'échelle du produit depuis
    # la décision du 2026-08-03. Depuis #1141, un outil masqué ne pose plus ses
    # questions : tant que la constante porte `questionnaire`, AUCUNE question
    # n'est posable, et c'est exactement le correctif. Les scénarios qui prouvent
    # autre chose — la cadence, l'opt-out, l'isolation hub — ont donc besoin de
    # se placer dans le monde d'APRÈS le retour de l'outil, sinon ils ne
    # prouveraient plus que le masquage, en boucle.
    #
    # À poser en `setup`, à rendre en `teardown` : la constante est globale au
    # processus, un test qui l'emprunte sans la rendre décide pour ses voisins.
    #
    #   setup    { montrer_types!("questionnaire") }
    #   teardown { restaurer_types_masques! }
    def montrer_types!(*kinds)
      @types_masques_originaux ||= Tool::HIDDEN_KINDS
      poser_types_masques(@types_masques_originaux - kinds.flatten.map(&:to_s))
    end

    # Refonte, étape 8 — la base de plantes est GELÉE (`Plant::Gel`). Les tests
    # qui éprouvent son écriture (tableurs, API, Nova) la dégèlent le temps
    # d'un test — même règle que ci-dessous : posé en `setup`, rendu en
    # `teardown`.
    #
    #   setup    { lever_le_gel_des_plantes! }
    #   teardown { regeler_les_plantes! }
    def lever_le_gel_des_plantes! = Plant::Gel.degeler!
    def regeler_les_plantes! = Plant::Gel.regeler!

    def restaurer_types_masques!
      return if @types_masques_originaux.nil?

      poser_types_masques(@types_masques_originaux)
      @types_masques_originaux = nil
    end

    private def poser_types_masques(liste)
      silence_warnings { Tool.const_set(:HIDDEN_KINDS, liste.freeze) }
    end
  end
end

# #1445 — AUCUN TEST NE SORT SUR LE WEB. Un message qui contient un lien
# programme la récupération de son aperçu ; un banc qui exécute les jobs
# (`perform_enqueued_jobs`) partirait chercher la page. Ce transport refuse
# tout, et les tests d'aperçu posent le leur.
LinkPreview.fetcher = LinkPreview::Fetcher.new(transport: ->(*) { raise LinkPreview::Fetcher::Refus, "pas de réseau en test" })
