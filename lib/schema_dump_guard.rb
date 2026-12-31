# ── #1250 — ON NE DUMPE PAS `db/schema.rb` DEPUIS UNE BASE PARTAGÉE ──────────
#
# LA RÈGLE RETENUE, en une phrase : **`db/schema.rb` ne se dumpe jamais depuis
# `terranova_2026_development`** — la seule base de ce projet qu'aucun
# répertoire de travail ne possède — et le chemin sanctionné pour le régénérer
# est `bin/schema-dump`, qui reconstruit une base JETABLE à partir du
# `db/schema.rb` versionné, y joue les migrations de la branche, dumpe, et
# supprime la base.
#
# ── POURQUOI CELLE-LÀ, ET PAS LES DEUX AUTRES ───────────────────────────────
#
# 1. « Une base de dév par répertoire de travail, comme les bases de test
#    (#968). » C'est la symétrie qui vient à l'esprit, et c'est un mauvais
#    marché ICI. Une base de test se reconstruit en quelques secondes et ne
#    contient rien ; une base de DÉV contient le décor — le hub, les projets,
#    les pièces jointes, ce que quelqu'un a saisi à la main pour regarder un
#    écran. Dériver son nom du chemin, c'est (a) rendre orpheline d'un coup la
#    base de dév de Michael, qui garde ce décor, et (b) demander à chacun des
#    ~60 worktrees d'une nuit un `db:prepare` + `db:seed` complet avant de
#    pouvoir booter — pour un décor vide dont l'agent n'a presque jamais besoin.
#    Et le ramassage de #1191 ne les reprendrait pas : il est verrouillé sur le
#    préfixe `terranova_2026_test`, volontairement, pour ne jamais approcher une
#    base de dév ou de prod. On accumulerait 60 bases que personne ne collecte.
#    Cette option reste disponible pour qui la veut, en UNE variable :
#    `TN_BASE_DEV=ma_base` (voir `config/database.yml`). Opt-in, pas imposée.
#
# 2. « Refuser `db:migrate` hors du dépôt principal. » Deux défauts. D'abord ça
#    ne protège pas le dépôt principal, où la divergence vit AUSSI — la base
#    mesurée le 2026-09-16 était devenue fausse depuis le poste de Michael comme
#    depuis le clone nocturne. Ensuite « le dépôt principal » n'est pas
#    décidable : il y a deux clones sur cette machine (`~/code/terranova-2026`
#    et `~/code/nightly/repos/terranova-2026`), chacun légitime, chacun avec ses
#    worktrees. Toute heuristique pour les départager aurait été un pari.
#
# 3. La règle retenue est la seule qui vise l'ACTE qui fait le dégât — écrire
#    `db/schema.rb` d'après une base dont l'état ne dit pas l'intention de la
#    branche — plutôt que l'une de ses causes. Elle vaut pour tout le monde, du
#    dépôt principal au dernier worktree, elle ne demande à personne de savoir
#    où il se trouve, et elle laisse `bin/rails db:migrate` faire ce pour quoi
#    on l'appelle en dév : tenir SON décor à jour. Seule l'écriture du fichier
#    versionné est refusée.
#
# ── LE COÛT, POUR UN AGENT NOCTURNE ─────────────────────────────────────────
#
# Un agent qui ajoute une migration ne peut plus obtenir son `db/schema.rb` par
# `bin/rails db:migrate` : la tâche lève ici, APRÈS avoir migré (le décor local
# est à jour, rien n'est perdu), et le message lui donne la commande. Il tape
# `bin/schema-dump` — de l'ordre de 30 s, le temps de charger 191 tables dans
# une base neuve — et obtient un schéma DÉTERMINISTE : celui de la branche de
# base, plus ses migrations à elle, rien d'autre. C'est-à-dire exactement le
# diff qu'il aurait dû écrire à la main. Le coût est donc une demi-minute
# machine, contre une PR qui supprime quatre colonnes de `main`.
#
# `TN_DUMP_SCHEMA_AUTORISE=1` lève le refus pour qui sait ce qu'il fait.
module SchemaDumpGuard
  # La base de développement partagée : une seule, nommée en clair. Ce n'est pas
  # une heuristique — c'est la valeur par défaut de `config/database.yml`, celle
  # qu'on obtient quand on ne pose rien.
  SHARED_DATABASE = "terranova_2026_development".freeze

  class Refusal < StandardError; end

  # Rend le message de refus, ou `nil` si le dump est permis. Fonction pure :
  # c'est elle qu'on teste, l'interception ci-dessous n'étant qu'un branchement.
  def self.refusal(base_name:, autorise: ENV["TN_DUMP_SCHEMA_AUTORISE"])
    return nil unless base_name.to_s == SHARED_DATABASE
    return nil if autorise.to_s == "1"

    <<~MSG
      #1250 — refus de dumper db/schema.rb depuis `#{SHARED_DATABASE}`.

      Cette base est PARTAGÉE : le dépôt principal, le clone nocturne et tous
      leurs worktrees y jouent les migrations de LEURS branches. Son état ne dit
      donc pas l'intention de la branche courante — il dit le mélange de toutes.
      Mesuré le 2026-09-16 : les 3 colonnes `google_*` de `schedule_entries` et
      leur index manquaient, `beyond_package` d'une branche non mergée y était.
      Un dump aurait supprimé quatre objets de `main` dans une PR sans rapport.

      Si tu viens de lancer `db:migrate` : la migration A ÉTÉ appliquée, ton
      décor local est à jour, rien n'est perdu. Ce qui est refusé, c'est la
      seule écriture du fichier versionné.

      Pour régénérer db/schema.rb :

          bin/schema-dump

      Il reconstruit une base JETABLE depuis le db/schema.rb versionné, y joue
      les migrations de la branche, dumpe, et supprime la base. Le diff obtenu
      ne porte que ta migration.

      Pour travailler sur ta propre base de dév (isolée, à toi) :

          TN_BASE_DEV=terranova_2026_dev_a_moi bin/rails db:prepare

      Pour passer outre en connaissance de cause :

          TN_DUMP_SCHEMA_AUTORISE=1 …
    MSG
  end

  # ── L'interception ────────────────────────────────────────────────────────
  # `ActiveRecord::Tasks::DatabaseTasks.dump_schema` est le SEUL point par
  # lequel Rails 8.1 écrit `db/schema.rb` : `db:migrate`, `db:rollback`,
  # `db:prepare` (via `prepare_all`) et `db:schema:dump` y passent tous
  # (activerecord-8.1.3.1, `tasks/database_tasks.rb` l. 197-200 et 438,
  # `railties/databases.rake` l. 478). Une garde posée ici n'a pas de trou à
  # surveiller ; une garde posée sur les tâches rake en aurait eu un par chemin.
  module Interception
    def dump_schema(db_config, *args, **options)
      message = SchemaDumpGuard.refusal(base_name: db_config.database)
      raise SchemaDumpGuard::Refusal, message if message

      super
    end
  end
end
