require "test_helper"

# ── #1042 (ISC-914) — L'ISOLATION DES BASES DE WORKER EST UN TEST ────────────
#
# Rails crée une base par worker quand il parallélise ; #968 avait déjà rendu le
# NOM de la base propre à chaque répertoire de travail, pour que deux clones ou
# deux worktrees ne s'écrasent plus. Il restait un maillon non prouvé : que les
# workers d'UN MÊME run soient bien, chacun, sur la sienne.
#
# Non prouvé veut dire invisible : quand ça casse, on ne lit pas « les workers
# partagent une base », on lit des interblocages PostgreSQL et des violations de
# clé étrangère attribués au code testé — et l'on cherche le bug là où il n'est
# pas. C'est le coût qu'a payé l'enquête de #1042.
#
# Ce banc-ci est donc l'oracle : il regarde la base sur laquelle SON processus
# travaille et vérifie qu'elle porte le numéro de son worker. Il ne simule rien,
# il observe le run en cours.
class ParallelWorkerDatabasesTest < ActiveSupport::TestCase
  test "chaque worker parallèle travaille sur SA propre base" do
    number = ActiveSupport::TestCase::WORKER_DATABASE[:number]

    # Sous le seuil de parallélisation (50 tests) Rails ne forke pas : le
    # processus unique travaille sur la base mère, ce qui est correct. On le dit
    # plutôt que de faire semblant d'avoir vérifié quelque chose.
    if number.nil?
      skip "run non parallélisé (sous le seuil de #{ActiveSupport.test_parallelization_threshold} tests) — " \
           "une seule base, pas de worker à isoler"
    end

    base = ActiveRecord::Base.connection_db_config.database
    assert_equal ActiveSupport::TestCase::WORKER_DATABASE[:base], base,
      "la base du processus a changé depuis le fork"
    assert base.end_with?("_#{number}"),
      "le worker #{number} travaille sur #{base}, qui n'est pas la sienne : " \
      "tous les workers écriraient au même endroit"

    # Et elle existe pour de vrai, avec le schéma chargé — pas juste un nom.
    assert_equal base, ActiveRecord::Base.connection.select_value("select current_database()")
    assert_includes ActiveRecord::Base.connection.tables, "recordings"
  end
end
