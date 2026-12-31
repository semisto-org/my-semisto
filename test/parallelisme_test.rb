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
    retained, reason = Parallelisme.decision(:number_of_processors, env: { "PARALLEL_WORKERS" => "1" })

    assert_equal 1, retained
    assert_equal "PARALLEL_WORKERS=1", reason
  end

  test "PARALLEL_WORKERS prime aussi sur un nombre demandé explicitement" do
    retained, = Parallelisme.decision(3, env: { "PARALLEL_WORKERS" => "7" })

    assert_equal 7, retained
  end

  test "une lecture basse sous charge est relevée au plancher" do
    retained, reason = Parallelisme.decision(:number_of_processors, env: {}, detecte: 1, cap: 10)

    assert_equal Parallelisme::FLOOR, retained
    assert_match(/plancher/, reason)
  end

  test "le plancher ne dépasse jamais le matériel réel" do
    retained, = Parallelisme.decision(:number_of_processors, env: {}, detecte: 1, cap: 2)

    assert_equal 2, retained, "sur une machine à 2 cœurs on ne demande pas 4 workers"
  end

  test "une lecture haute est plafonnée au matériel réel" do
    retained, reason = Parallelisme.decision(:number_of_processors, env: {}, detecte: 16, cap: 10)

    assert_equal 10, retained
    assert_match(/plafonn/, reason)
  end

  test "une lecture nominale passe telle quelle" do
    retained, reason = Parallelisme.decision(:number_of_processors, env: {}, detecte: 10, cap: 10)

    assert_equal 10, retained
    assert_equal "10 cœurs détectés", reason
  end

  test "un nombre demandé explicitement est respecté" do
    retained, = Parallelisme.decision(3, env: {})

    assert_equal 3, retained
  end

  test "le plafond matériel de cette machine est plausible" do
    assert_operator Parallelisme.hardware_cores, :>=, 1
    assert_operator Parallelisme.detected_cores, :>=, 1
  end

  # ── L'annonce ──────────────────────────────────────────────────────────────
  test "le mode est annoncé même avec un seul worker — le cas où Rails se tait" do
    assert_match(/UN SEUL PROCESSUS — aucune/, announcement(size: 1, parallelise: false))
  end

  test "le mode est annoncé sous le seuil de parallélisation" do
    row = announcement(size: 8, parallelise: false)

    assert_match(/UN SEUL PROCESSUS \(sous le seuil/, row)
    assert_match(/50 tests/, row)
  end

  test "le mode est annoncé quand la suite est parallélisée" do
    assert_match(/8 processus en parallèle/, announcement(size: 8, parallelise: true))
  end

  test "l'annonce porte toujours le nombre de tests, la raison et son origine" do
    [ [ 1, false ], [ 8, false ], [ 8, true ] ].each do |size, parallelise|
      row = announcement(size: size, parallelise: parallelise)

      assert_match(/\A\[banc\] 4242 tests — /, row)
      assert_match(/· raison de test ·/, row)
      assert_match(/réglé par test\/quelque_part\.rb:12\z/, row)
    end
  end

  # ── La garde : `parallelize` est une GLOBALE, pas un réglage de classe ──────
  # C'est LA cause du run silencieux de #1083 : `test/lib/sentry_scrubber_test.rb`
  # demandait `workers: 1` pour lui-même et l'imposait à toute la suite, parce
  # que `parallelize` écrit `Minitest.parallel_executor` (activesupport
  # `test_case.rb` l. 125). Le piège se retend au premier copier-coller ; on le
  # rend donc rouge au lieu de le laisser coûter une seconde enquête.
  ALLOWED_CALLERS = [ "test/test_helper.rb", "test/application_system_test_case.rb" ].freeze

  test "seuls les deux fichiers de tête appellent parallelize" do
    offenders = Dir[Rails.root.join("test/**/*.rb")].filter_map do |path|
      relative = path.delete_prefix("#{Rails.root}/")
      next if ALLOWED_CALLERS.include?(relative)
      next unless File.read(path).match?(/^\s*parallelize\(/)

      relative
    end

    assert_empty offenders,
      "#{offenders.join(', ')} appelle(nt) `parallelize` : ce n'est pas un réglage de classe, " \
      "c'est `Minitest.parallel_executor`, une globale — le dernier fichier chargé décide pour " \
      "TOUTE la suite. Pour qu'un banc ne parte pas en parallèle, il n'y a rien à faire : les " \
      "workers de Rails sont des processus, chacun joue ses tests l'un après l'autre (#1083)."
  end

  test "l'exécuteur installé est bien celui qui parle" do
    assert_kind_of Parallelisme::AnnouncementItem, Minitest.parallel_executor,
      "l'enveloppe bavarde a été remplacée — la suite peut redevenir muette"
  end

  private
    # Construit une ligne d'annonce sans lancer de run : on renseigne les deux
    # variables que Rails calcule au démarrage, et on lit ce qui serait imprimé.
    def announcement(size:, parallelise:)
      runner = Parallelisme::AnnouncementItem.new(
        size: size, with: :processes, threshold: 50,
        reason: "raison de test", origin: "test/quelque_part.rb:12"
      )
      runner.instance_variable_set(:@tests_count, 4242)
      runner.instance_variable_set(:@parallelized, parallelise)
      runner.instance_variable_set(:@parallel_executor, Struct.new(:size).new(size)) if parallelise
      runner.send(:execution_info)
    end
end
