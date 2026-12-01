# ── #1083 — LA SUITE DIT TOUJOURS COMMENT ELLE TOURNE ────────────────────────
#
# Le défaut n'était pas la lenteur, c'était le SILENCE. Un `bin/rails test` qui
# joue 5 688 tests dans un seul processus met vingt minutes et ne l'annonce
# nulle part : à l'écran, c'est indiscernable d'un blocage. On l'interrompt, on
# relance, on soupçonne son propre code, on cherche un interblocage PostgreSQL.
# C'est arrivé plusieurs fois sur cette machine — trois à quatre agents en
# parallèle, la configuration normale de ce dépôt.
#
# ── D'OÙ VIENT LE SILENCE, EXACTEMENT ────────────────────────────────────────
#
# `ActiveSupport::Testing::ParallelizeExecutor#execution_info`
# (activesupport-8.1.3.1, `parallelize_executor.rb` l. 72-78) :
#
#     def execution_info
#       if parallelized?      then "Running … in parallel using …"
#       elsif many_workers?   then "Running … in a single process (threshold …)"
#       end                   # ← sinon nil
#     end
#
# `many_workers?` (l. 60-62) est `size > 1`. Quand le nombre de workers vaut 1,
# aucune des deux branches ne s'applique : la méthode rend `nil`, et
# `show_execution_info` (l. 68-70) exécute `puts nil` — une ligne vide. Le seul
# cas où la suite tourne le PLUS lentement est aussi le seul où elle se tait.
#
# ── ET POURQUOI LE NOMBRE DE WORKERS TOMBAIT À 1 ─────────────────────────────
#
# `parallelize` (activesupport `test_case.rb` l. 113-126) N'EST PAS un réglage
# de classe malgré sa syntaxe : sa dernière ligne écrit
# `Minitest.parallel_executor`, une GLOBALE. Trois fichiers du dépôt
# l'appelaient ; sur un run complet, le dernier chargé gagnait pour TOUT LE
# MONDE. `test/lib/sentry_scrubber_test.rb` demandait `workers: 1` pour lui-même
# et l'imposait aux 5 688 autres tests. Mesuré le 2026-09-06 sur cette branche :
# `bin/rails test` → executor size=1, aucune ligne d'annonce ;
# `bin/rails test test/parallel_worker_databases_test.rb` → size=10.
#
# Ce fichier fait donc deux choses, et rien d'autre :
#
#   1. il ENVELOPPE chaque appel à `parallelize`, d'où qu'il vienne, dans un
#      exécuteur dont `execution_info` ne rend JAMAIS `nil` — et qui dit en plus
#      QUI a fixé le nombre (fichier:ligne). Un stomp futur sera visible à la
#      première ligne de la sortie au lieu de coûter une enquête ;
#   2. il pose un PLANCHER au nombre de workers déduit de la machine, plafonné
#      par le matériel réel, pour qu'une lecture basse ne dégrade pas la suite
#      d'un facteur huit sans qu'on s'en aperçoive.
#
# `PARALLEL_WORKERS` prime sur tout — c'est l'échappatoire quand on veut une
# sortie lisible (`PARALLEL_WORKERS=1 bin/rails test …`).
module Parallelisme
  # Pourquoi 4 : en dessous, la suite complète repasse au-dessus du quart
  # d'heure sur cette machine (mesure #1083 : 1 worker → 20 min, 8 → ~12 min).
  # Le plancher ne s'applique jamais au-delà du matériel réellement disponible.
  PLANCHER = 4

  # ── La décision, isolée et pure, pour être TESTABLE ────────────────────────
  # Rend `[nombre_de_workers, raison_lisible]`. La raison finit dans la ligne
  # d'annonce : une décision qu'on ne peut pas lire est une décision qu'on
  # re-débat tous les six mois.
  def self.decision(demande, env: ENV, detecte: nil, plafond: nil)
    forced = env["PARALLEL_WORKERS"]
    return [ forced.to_i, "PARALLEL_WORKERS=#{forced}" ] if forced

    return [ Integer(demande), "#{demande} demandé explicitement" ] unless demande == :number_of_processors

    detecte ||= coeurs_detectes
    plafond ||= coeurs_materiels
    plancher = [ PLANCHER, plafond ].min
    retenu = detecte.clamp(plancher, plafond)

    raison =
      if retenu > detecte
        "#{detecte} cœur(s) lu(s) — plancher #{plancher} appliqué (matériel : #{plafond})"
      elsif retenu < detecte
        "#{detecte} cœurs lus — plafonné au matériel (#{plafond})"
      else
        "#{detecte} cœurs détectés"
      end

    [ retenu, raison ]
  end

  # Ce que Rails lit lui-même (`test_case.rb` l. 118) : `Etc.nprocessors`, sans
  # fork, donc robuste. Mesuré le 2026-09-06 sur ce Mac à vide ET sous charge
  # artificielle (load 11,4) : 10 dans les deux cas.
  def self.coeurs_detectes
    (Concurrent.available_processor_count || Concurrent.processor_count).floor
  end

  # Le plafond : on ne sur-parallélise jamais.
  # Sous quota cgroup (conteneur, CI), le quota EST le plafond — un plancher qui
  # le dépasserait ferait ramer le runner au lieu de l'accélérer.
  # Sinon on prend la plus haute des deux lectures disponibles : une lecture
  # matérielle basse est un accident, jamais une machine qui rétrécit.
  def self.coeurs_materiels
    @coeurs_materiels ||=
      if (quota = Concurrent.cpu_quota)
        [ quota.floor, 1 ].max
      else
        [ Concurrent.processor_count.to_i, lecture_materielle, 1 ].max
      end
  end

  # Seconde source, indépendante de `Etc.nprocessors`. Elle peut échouer — c'est
  # même exactement ce que fait `Concurrent.physical_processor_count`, qui forke
  # `/usr/sbin/sysctl` et rend **1** en silence quand le fork échoue
  # (concurrent-ruby-1.3.8 `processor_counter.rb` l. 94 : `rescue; return 1`).
  # Reproduit le 2026-09-06 : sous `RLIMIT_NOFILE=8`, `physical_processor_count`
  # rend 1 sur une machine à 10 cœurs. On absorbe donc l'échec par 0, jamais
  # par une valeur qui a l'air vraie.
  def self.lecture_materielle
    case RbConfig::CONFIG["target_os"]
    when /darwin/ then IO.popen([ "/usr/sbin/sysctl", "-n", "hw.ncpu" ], &:read).to_i
    when /linux/  then File.read("/proc/cpuinfo").scan(/^processor\s*:/).size
    else 0
    end
  rescue StandardError
    0
  end

  # ── L'exécuteur bavard ─────────────────────────────────────────────────────
  # Même contrat que celui de Rails, à une chose près : `execution_info` rend
  # TOUJOURS une ligne. C'est tout le remède.
  class Annonce < ActiveSupport::Testing::ParallelizeExecutor
    def initialize(size:, with:, threshold:, raison:, origine:)
      super(size: size, with: with, threshold: threshold)
      @raison = raison
      @origine = origine
    end

    UNITES = { processes: "processus", threads: "fils" }.freeze

    private
      def execution_info
        "[banc] #{tests_count} test#{'s' if tests_count > 1} — #{mode} · #{@raison} · réglé par #{@origine}"
      end

      def mode
        if parallelized?
          "#{parallel_executor.size} #{UNITES.fetch(parallelize_with, parallelize_with)} en parallèle"
        elsif size > 1
          "UN SEUL PROCESSUS (sous le seuil de parallélisation : #{threshold} tests)"
        else
          "UN SEUL PROCESSUS — aucune parallélisation, la suite sera lente"
        end
      end
  end

  # ── Le branchement ─────────────────────────────────────────────────────────
  # Prependé au singleton d'`ActiveSupport::TestCase`, donc actif pour TOUS les
  # appelants de `parallelize`, y compris ceux qu'on n'a pas écrits et ceux
  # qu'on écrira. On ne change pas la sémantique de Rails (le dernier appel
  # gagne toujours) : on la rend LISIBLE.
  module Tracage
    def parallelize(workers: :number_of_processors, **reste)
      retenu, raison = Parallelisme.decision(workers)
      origine = Parallelisme.origine(caller_locations(1, 6))

      super(workers: retenu, **reste)

      pose = Minitest.parallel_executor
      Minitest.parallel_executor = Parallelisme::Annonce.new(
        size: pose.size, with: pose.parallelize_with, threshold: pose.threshold,
        raison: raison, origine: origine
      )
    end
  end

  # `fichier:ligne` relatif à la racine — la seule information qui manquait le
  # jour où la suite est passée à un worker sans que personne ne sache d'où.
  def self.origine(locations)
    racine = "#{Rails.root}/"
    emplacement = Array(locations).find { |l| !l.path.include?("/gems/") } || Array(locations).first
    return "appelant inconnu" if emplacement.nil?

    "#{emplacement.path.delete_prefix(racine)}:#{emplacement.lineno}"
  end
end

ActiveSupport::TestCase.singleton_class.prepend(Parallelisme::Tracage)
