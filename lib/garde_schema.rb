# ── #1250 — `db/schema.rb` NE RÉGRESSE PAS ───────────────────────────────────
#
# Le schéma est un DUMP : il dit l'état de la base d'où il a été pris, pas
# l'intention de la branche. Quand cette base est partagée entre répertoires de
# travail — c'est le cas de `terranova_2026_development`, une seule base pour le
# dépôt principal, le clone nocturne et leurs soixante worktrees — le dump
# ramasse les colonnes des AUTRES branches et perd celles que la base n'a pas
# encore, ou plus.
#
# Mesuré le 2026-09-16 sur la base de dév de la machine : les trois colonnes
# `google_*` de `schedule_entries` et leur index partiel, présents sur `main`,
# ABSENTS de la base ; `beyond_package` sur `timesheets`, présent en base et sur
# aucune branche mergée. Un `bin/rails db:migrate` y suffisait pour livrer une
# PR qui supprime quatre objets que personne n'a voulu supprimer. Deux agents
# (#1241/PR #1247 et #1242/PR #1248) l'ont vu la même nuit et l'ont réparé à la
# main — parce qu'ils étaient attentifs, pas parce que quoi que ce soit les
# arrêtait.
#
# Cette garde est ce qui les arrête. Elle est le PENDANT de
# `SchemaSansFantomeTest` (#775), qui attrape les objets qui APPARAISSENT sans
# migration ; ici on attrape ceux qui DISPARAISSENT sans migration.
#
# ── LA RÈGLE ────────────────────────────────────────────────────────────────
#
#   Un objet (table, colonne, index) présent dans le `db/schema.rb` de la
#   branche de base et absent de celui de la branche courante doit être porté
#   par une migration AJOUTÉE PAR LA BRANCHE. Sinon la porte rougit, en nommant
#   l'objet.
#
# La comparaison se fait sur du TEXTE, pas sur des bases : `git show <base>:…`
# d'un côté, le fichier de travail de l'autre. Aucune connexion, quelques
# dizaines de millisecondes, et surtout aucun risque de mesurer la base qui est
# justement le problème.
#
# ── CE QU'ELLE NE FAIT PAS ──────────────────────────────────────────────────
#
# Elle ne dit rien des objets AJOUTÉS (c'est #775), ni des changements de type
# ou de défaut. Elle se tait quand la branche de base est introuvable (dépôt
# sans `origin/main`, checkout superficiel de CI) : une garde locale qui ne peut
# pas lire sa référence ne doit pas inventer un verdict. `TN_SCHEMA_REF_BASE`
# force la référence.
require "open3"
require "set"

module GardeSchema
  REFS_CANDIDATES = %w[origin/main main].freeze

  # Un objet du schéma. `colonnes` n'est renseigné que pour les index — il sert
  # à savoir qu'un index disparaît PARCE QUE sa colonne disparaît (PostgreSQL
  # supprime les index d'une colonne avec elle, sans qu'aucune migration ne les
  # nomme).
  Objet = Struct.new(:sorte, :table, :nom, :colonnes, keyword_init: true) do
    def cle = "#{sorte}/#{table}/#{nom}"

    def to_s
      case sorte
      when :table then %(table "#{table}")
      when :colonne then %(colonne "#{table}.#{nom}")
      when :index then %(index "#{nom}" sur "#{table}" (#{Array(colonnes).join(', ')}))
      end
    end
  end

  class << self
    # ── Lecture d'un `schema.rb` ──────────────────────────────────────────────
    # Un analyseur de lignes, volontairement bête : le fichier est engendré par
    # Rails, sa forme est stable, et un analyseur bête ne se trompe que de façon
    # visible. Retourne un Hash clé → Objet pour que la comparaison soit une
    # différence d'ensembles.
    def objets(source)
      table = nil
      source.to_s.each_line.with_object({}) do |row, objects|
        if (m = row.match(/^\s*create_table "([a-z0-9_]+)"/))
          table = m[1]
          ajouter(objects, Objet.new(sorte: :table, table: table, nom: table))
        elsif table.nil?
          next
        elsif (m = row.match(/^\s*t\.index \[(?<colonnes>[^\]]*)\], name: "(?<nom>[^"]+)"/))
          cols = m[:colonnes].scan(/"([^"]+)"/).flatten
          ajouter(objects, Objet.new(sorte: :index, table: table, nom: m[:nom], colonnes: cols))
        elsif (m = row.match(/^\s*t\.[a-z_]+ "([a-z0-9_]+)"/))
          ajouter(objects, Objet.new(sorte: :colonne, table: table, nom: m[1]))
        elsif row.match?(/^  end\s*$/)
          table = nil
        end
      end
    end

    # ── Ce qui a disparu, et ce qui l'explique ───────────────────────────────
    #
    # Une migration « porte » une suppression dès lors qu'elle NOMME ce qui
    # disparaît : `drop_table :x`, `remove_column :x, :y`, `rename_column`,
    # `t.remove`, un `execute` en SQL brut… On ne cherche pas à reconnaître
    # chaque forme — ce serait une course perdue contre l'imagination des
    # migrations. On demande seulement que la branche PARLE de l'objet. Une
    # suppression volontaire en parle toujours ; un dump accidentel, jamais.
    def inexpliques(avant:, apres:, migrations:)
      former = objets(avant)
      new = objets(apres)
      text = migrations.to_s

      lost = (former.keys - new.keys).map { |key| former[key] }
      lost_tables = lost.select { |o| o.sorte == :table }.map(&:nom)

      unexplained = lost.reject { |object| explique?(object, text, lost_tables, lost) }
      unexplained.sort_by { |o| [ o.table, o.sorte.to_s, o.nom ] }
    end

    def explique?(object, text, lost_tables, lost)
      case object.sorte
      when :table
        mentionne?(text, object.table)
      when :colonne
        return true if lost_tables.include?(object.table) && mentionne?(text, object.table)

        mentionne?(text, object.table) && mentionne?(text, object.nom)
      when :index
        return true if mentionne?(text, object.nom)
        return true if lost_tables.include?(object.table) && mentionne?(text, object.table)

        # Un index tombe avec sa colonne : si la colonne indexée disparaît ET
        # que la branche l'assume, l'index est assumé avec elle.
        lost_columns = lost.select { |o| o.sorte == :colonne && o.table == object.table }.map(&:nom)
        Array(object.colonnes).any? do |column|
          lost_columns.include?(column) && mentionne?(text, object.table) && mentionne?(text, column)
        end
      end
    end

    def mentionne?(text, word)
      text.match?(/(?<![a-z0-9_])#{Regexp.escape(word)}(?![a-z0-9_])/i)
    end

    # ── Le message ───────────────────────────────────────────────────────────
    # Il NOMME chaque objet perdu : c'est tout l'intérêt de la garde. Un
    # « db/schema.rb a changé » n'aurait rien appris aux deux agents du
    # 2026-09-16, qui savaient déjà que leur diff était gros.
    def message(lost, ref_base:)
      <<~MSG
        #{lost.size} objet(s) de db/schema.rb DISPARAISSENT par rapport à #{ref_base},
        sans qu'aucune migration de cette branche ne porte la suppression :

        #{lost.map { |o| "  · #{o}" }.join("\n")}

        C'est la signature d'un `db/schema.rb` dumpé depuis une base PARTAGÉE
        (`terranova_2026_development`, commune au dépôt principal, au clone
        nocturne et à tous les worktrees) : le dump perd ce que la base n'a pas,
        même si `main` l'a. Voir #1250.

        Ce qu'on fait, dans l'ordre :

          1. git checkout #{ref_base} -- db/schema.rb     # on repart du schéma de la branche de base
          2. bin/schema-dump                              # on redumpe depuis une base JETABLE
          3. git diff -- db/schema.rb                     # on relit : le diff ne doit porter QUE la migration de la branche

        Si la suppression est VOULUE, écris la migration qui la porte : la garde
        la reconnaîtra.
      MSG
    end

    # ── L'accès à git ────────────────────────────────────────────────────────
    # Tout passe par `Open3.capture3` avec un tableau d'arguments : aucun shell,
    # donc aucune interpolation à surveiller. Un échec rend `nil`, jamais une
    # exception : la garde se tait plutôt que de mentir.
    def git(root, *args)
      output, _error, status = Open3.capture3("git", "-C", root.to_s, *args)
      status.success? ? output : nil
    rescue StandardError
      nil
    end

    def ref_de_base(root)
      forced = ENV["TN_SCHEMA_REF_BASE"].to_s
      return forced unless forced.empty?

      REFS_CANDIDATES.find { |ref| git(root, "rev-parse", "--verify", "--quiet", "#{ref}^{commit}") }
    end

    # Le point de fourche avec la branche de base. On compare à la fourche et
    # non à la tête de `main` : une colonne ajoutée sur `main` APRÈS la fourche
    # est absente de la branche sans que ce soit une régression.
    def point_de_base(root)
      ref = ref_de_base(root)
      return nil unless ref

      base = git(root, "merge-base", ref, "HEAD")&.strip
      base.nil? || base.empty? ? nil : base
    end

    def schema_de(root, commit)
      git(root, "show", "#{commit}:db/schema.rb")
    end

    # Les migrations que la branche AJOUTE : présentes dans le répertoire de
    # travail, absentes du commit de base. On lit le répertoire plutôt que
    # `git diff`, pour couvrir aussi une migration pas encore committée — c'est
    # l'état normal d'une branche en cours d'écriture.
    def migrations_de_la_branche(root, commit)
      known = git(root, "ls-tree", "-r", "--name-only", commit, "--", "db/migrate", "db/queue_migrate")
        .to_s.lines(chomp: true).to_set

      Dir[File.join(root.to_s, "db", "{migrate,queue_migrate}", "*.rb")].reject do |path|
        known.include?(path.delete_prefix("#{root}/"))
      end.sort.map { |path| File.read(path) }.join("\n")
    end

    # ── Le verdict ───────────────────────────────────────────────────────────
    # Rend `nil` quand il n'y a rien à dire OU quand la référence est
    # illisible ; sinon le message qui nomme les objets perdus.
    def verdict(racine: Rails.root.to_s)
      base = point_de_base(racine)
      return nil unless base

      before = schema_de(racine, base)
      return nil if before.nil? || before.empty?

      after = File.read(File.join(racine.to_s, "db", "schema.rb"))
      lost = inexpliques(avant: before, apres: after, migrations: migrations_de_la_branche(racine, base))
      return nil if lost.empty?

      message(lost, ref_base: base[0, 12])
    end

    private

    def ajouter(objects, object) = objects[object.cle] = object
  end
end
