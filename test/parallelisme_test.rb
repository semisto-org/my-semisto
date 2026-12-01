require "test_helper"

# ── #1083 — LE MODE DE LA SUITE EST UN INVARIANT, DONC UN TEST ───────────────
#
# Deux choses sont épinglées ici, et elles ne se recouvrent pas :
#
#   1. la DÉCISION du nombre de workers (plancher, plafond matériel, priorité de
#      `PARALLEL_WORKERS`) — une fonction pure, donc mesurable sans run ;
#   2. l'ANNONCE — qu'aucun chemin, pas même celui d'un worker unique, ne rende
#      une ligne vide. C'est le défaut d'origine : `execution_info` de Rails rend
#      `nil` dès que `size <= 1` et que rien n'a été parallélisé
#      (activesupport-8.1.3.1 `parallelize_executor.rb` l. 72-78), si bien que le
#      run le plus lent est le seul qui se taise.
class ParallelismeTest < ActiveSupport::TestCase
  test "PARALLEL_WORKERS prime sur tout le reste" do
    retenu, raison = Parallelisme.decision(:number_of_processors, env: { "PARALLEL_WORKERS" => "1" })

    assert_equal 1, retenu
    assert_equal "PARALLEL_WORKERS=1", raison
  end

  test "PARALLEL_WORKERS prime aussi sur un nombre demandé explicitement" do
    retenu, = Parallelisme.decision(3, env: { "PARALLEL_WORKERS" => "7" })

    assert_equal 7, retenu
  end

  test "une lecture basse sous charge est relevée au plancher" do
    retenu, raison = Parallelisme.decision(:number_of_processors, env: {}, detecte: 1, plafond: 10)

    assert_equal Parallelisme::PLANCHER, retenu
    assert_match(/plancher/, raison)
  end

  test "le plancher ne dépasse jamais le matériel réel" do
    retenu, = Parallelisme.decision(:number_of_processors, env: {}, detecte: 1, plafond: 2)

    assert_equal 2, retenu, "sur une machine à 2 cœurs on ne demande pas 4 workers"
  end

  test "une lecture haute est plafonnée au matériel réel" do
    retenu, raison = Parallelisme.decision(:number_of_processors, env: {}, detecte: 16, plafond: 10)

    assert_equal 10, retenu
    assert_match(/plafonn/, raison)
  end

  test "une lecture nominale passe telle quelle" do
    retenu, raison = Parallelisme.decision(:number_of_processors, env: {}, detecte: 10, plafond: 10)

    assert_equal 10, retenu
    assert_equal "10 cœurs détectés", raison
  end

  test "un nombre demandé explicitement est respecté" do
    retenu, = Parallelisme.decision(3, env: {})

    assert_equal 3, retenu
  end

  test "le plafond matériel de cette machine est plausible" do
    assert_operator Parallelisme.coeurs_materiels, :>=, 1
    assert_operator Parallelisme.coeurs_detectes, :>=, 1
  end

  # ── L'annonce ──────────────────────────────────────────────────────────────
  test "le mode est annoncé même avec un seul worker — le cas où Rails se tait" do
    assert_match(/UN SEUL PROCESSUS — aucune/, annonce(size: 1, parallelise: false))
  end

  test "le mode est annoncé sous le seuil de parallélisation" do
    ligne = annonce(size: 8, parallelise: false)

    assert_match(/UN SEUL PROCESSUS \(sous le seuil/, ligne)
    assert_match(/50 tests/, ligne)
  end

  test "le mode est annoncé quand la suite est parallélisée" do
    assert_match(/8 processus en parallèle/, annonce(size: 8, parallelise: true))
  end

  test "l'annonce porte toujours le nombre de tests, la raison et son origine" do
    [ [ 1, false ], [ 8, false ], [ 8, true ] ].each do |taille, parallelise|
      ligne = annonce(size: taille, parallelise: parallelise)

      assert_match(/\A\[banc\] 4242 tests — /, ligne)
      assert_match(/· raison de test ·/, ligne)
      assert_match(/réglé par test\/quelque_part\.rb:12\z/, ligne)
    end
  end

  # ── La garde : `parallelize` est une GLOBALE, pas un réglage de classe ──────
  # C'est LA cause du run silencieux de #1083 : `test/lib/sentry_scrubber_test.rb`
  # demandait `workers: 1` pour lui-même et l'imposait à toute la suite, parce
  # que `parallelize` écrit `Minitest.parallel_executor` (activesupport
  # `test_case.rb` l. 125). Le piège se retend au premier copier-coller ; on le
  # rend donc rouge au lieu de le laisser coûter une seconde enquête.
  APPELANTS_AUTORISES = [ "test/test_helper.rb", "test/application_system_test_case.rb" ].freeze

  test "seuls les deux fichiers de tête appellent parallelize" do
    coupables = Dir[Rails.root.join("test/**/*.rb")].filter_map do |chemin|
      relatif = chemin.delete_prefix("#{Rails.root}/")
      next if APPELANTS_AUTORISES.include?(relatif)
      next unless File.read(chemin).match?(/^\s*parallelize\(/)

      relatif
    end

    assert_empty coupables,
      "#{coupables.join(', ')} appelle(nt) `parallelize` : ce n'est pas un réglage de classe, " \
      "c'est `Minitest.parallel_executor`, une globale — le dernier fichier chargé décide pour " \
      "TOUTE la suite. Pour qu'un banc ne parte pas en parallèle, il n'y a rien à faire : les " \
      "workers de Rails sont des processus, chacun joue ses tests l'un après l'autre (#1083)."
  end

  test "l'exécuteur installé est bien celui qui parle" do
    assert_kind_of Parallelisme::Annonce, Minitest.parallel_executor,
      "l'enveloppe bavarde a été remplacée — la suite peut redevenir muette"
  end

  private
    # Construit une ligne d'annonce sans lancer de run : on renseigne les deux
    # variables que Rails calcule au démarrage, et on lit ce qui serait imprimé.
    def annonce(size:, parallelise:)
      executeur = Parallelisme::Annonce.new(
        size: size, with: :processes, threshold: 50,
        raison: "raison de test", origine: "test/quelque_part.rb:12"
      )
      executeur.instance_variable_set(:@tests_count, 4242)
      executeur.instance_variable_set(:@parallelized, parallelise)
      executeur.instance_variable_set(:@parallel_executor, Struct.new(:size).new(size)) if parallelise
      executeur.send(:execution_info)
    end
end
