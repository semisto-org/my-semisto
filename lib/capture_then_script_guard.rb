# frozen_string_literal: true

# ── #1350 — « CAPTURE PUIS SCRIPT » NE REVIENT PAS PAR LA PORTE DE DERRIÈRE ───
#
# #1344 a réparé le motif DANS les helpers partagés : `js_click`, `js_fill` et
# `js_submit` passent par `sur_le_noeud_vivant!`, qui rejoue le geste entier —
# `find` compris — quand le nœud capturé meurt avant d'être utilisé. Mais le
# motif était aussi RECOPIÉ À LA MAIN dans les bancs, et c'est ce que #1350 a
# retiré. Cette garde est ce qui l'empêche de revenir.
#
# LE MOTIF, EXACTEMENT : une variable locale reçoit un nœud (`el = find(…)`,
# `ligne = first(…)`, `champ = zone.find(…)`), puis une instruction ULTÉRIEURE
# passe cette variable — ou son `.native` — à `execute_script` /
# `evaluate_script`. Entre les deux il y a au moins un aller-retour WebDriver
# complet, pendant lequel un rendu Turbo peut remplacer le nœud ; Selenium lève
# alors `StaleElementReferenceError`, et le banc meurt là où le NŒUD est mort,
# pas là où le code a changé (c'est ce qui a fait accuser la PR #1336 à tort,
# le 2026-09-20).
#
# CE QUI N'EST PAS LE MOTIF, et que la garde laisse donc passer :
#   * un script qui ne reçoit que des chaînes, des nombres ou des tableaux —
#     il n'y a pas de nœud à périmer ;
#   * un nœud capturé et consommé DANS LA MÊME EXPRESSION
#     (`page.execute_script(JS, find("…"))`) — la fenêtre s'y réduit à la
#     résolution de l'argument, et il n'y a aucune instruction entre les deux ;
#   * une capture et un usage tous deux SOUS `sur_le_noeud_vivant!` — c'est
#     précisément la reprise partagée, et le geste entier s'y rejoue.
#
# LA LECTURE SE FAIT SUR L'AST, pas sur une expression régulière. Le relevé
# d'origine de l'issue était un `grep` : il manquait les appels écrits sur
# plusieurs lignes (`js_fill_selector` de `meeting_ended_notice_test`, par
# exemple) et comptait des sites sans le moindre nœud. Un arbre syntaxique n'a
# ni l'un ni l'autre défaut.
module CaptureThenScriptGuard
  # Les méthodes Capybara qui RENDENT un nœud (ou une collection de nœuds).
  CAPTURED = %i[find find_field find_button find_link first all].freeze

  # Les deux portes par lesquelles un nœud repart vers le navigateur.
  SCRIPTS = %i[execute_script evaluate_script].freeze

  # La reprise partagée : une capture et son usage tous deux à l'intérieur sont
  # couverts, puisque le bloc entier se rejoue.
  RESUME_FROM = :sur_le_noeud_vivant!

  # Exceptions EXPLICITES, chacune avec sa raison écrite en clair. Clé :
  # "chemin:ligne" de l'USAGE (la ligne de l'`execute_script`), valeur : pourquoi
  # ce site-là ne peut PAS passer par la reprise.
  #
  # ELLE EST VIDE, et ce n'est pas un oubli : au terme de #1350, les 52 usages
  # relevés passaient tous par la reprise partagée ou par un helper du socle.
  # Deux candidats ont été examinés et REFUSÉS, parce qu'une enveloppe plus large
  # les réglait mieux qu'une dispense :
  #   * `js_helpers_stale_node_test` (ISC-1418) éprouve la reprise elle-même —
  #     mais son geste est DÉJÀ écrit sous `sur_le_noeud_vivant!`, donc la règle
  #     l'accepte sans dispense ;
  #   * `link_affordance_test` mesure `document.activeElement === arguments[0]`,
  #     où l'identité du nœud EST l'oracle — la capture et les deux lectures ont
  #     donc été réunies sous une même enveloppe, ce qui garde l'oracle intact.
  #
  # Le mécanisme, lui, reste éprouvé : `CapturesOutsideResumptionTest` le fait taire sur
  # une fixture NOMMÉE, puis vérifie qu'une exception qui vise ailleurs ne fait
  # rien taire — sans quoi une liste vide laisserait croire à une porte éprouvée.
  EXCEPTIONS = {}.freeze

  Site = Struct.new(:fichier, :ligne, :variable, :capture_ligne, keyword_init: true) do
    def cle = "#{fichier}:#{ligne}"
  end

  class << self
    # Tous les sites À RISQUE du répertoire, exceptions comprises.
    def sites(racine: Dir.pwd, motif: "test/system/*.rb")
      Dir.glob(File.join(racine, motif)).sort.flat_map do |path|
        analyse(path, relatif: path.delete_prefix("#{racine}/"))
      end
    end

    # Les sites qui font ROUGIR : ceux qui ne sont pas dans la liste d'exceptions.
    def faulty(exceptions: EXCEPTIONS, **options)
      sites(**options).reject { |site| exceptions.key?(site.cle) }
    end

    # `nil` si tout va bien ; sinon un message qui dit QUOI FAIRE, pas seulement
    # combien. Un compte sans geste laisse chercher.
    def verdict(racine: Dir.pwd, motif: "test/system/*.rb", exceptions: EXCEPTIONS)
      remaining = faulty(racine: racine, motif: motif, exceptions: exceptions)
      return nil if remaining.empty?

      rows = remaining.map do |site|
        "  #{site.cle} — `#{site.variable}` est capturé ligne #{site.capture_ligne}, " \
          "puis passé à un script ligne #{site.ligne}."
      end
      <<~MESSAGE
        #{remaining.size} capture(s) de nœud passée(s) à execute_script/evaluate_script hors reprise (#1350) :

        #{rows.join("\n")}

        QUOI FAIRE, dans cet ordre :
          1. Le geste se réduit-il à un helper du socle ? Alors employez-le : il porte déjà la reprise.
               find + `arguments[0].click()`                → js_click(<les mêmes arguments que find>)
               find + `.value = …` + dispatch input/change  → js_fill(<libellé ou name du champ>)
               find + `arguments[0].form.requestSubmit(…)`  → js_submit(<sélecteur>)
          2. Sinon, envelopper le geste ENTIER — `find` COMPRIS — dans
             `sur_le_noeud_vivant!("ce que fait le geste") do … end`, en déplaçant la
             capture À L'INTÉRIEUR du bloc. C'est la reprise PARTAGÉE ; ne pas écrire
             une boucle de reprise locale (#1344 en a justement retiré une).
          3. Le geste a-t-il un EFFET (clic, soumission, envoi) ? Alors UN SEUL par bloc :
             deux gestes sous une même enveloppe repartiraient tous les deux à la reprise.
          4. Le rejeu est-il réellement impossible (l'identité du nœud EST l'oracle, ou le
             banc éprouve la reprise elle-même) ? Alors ajouter une entrée dans
             CaptureThenScriptGuard::EXCEPTIONS — clé "#{remaining.first.cle}" — avec la
             raison écrite en toutes lettres.
      MESSAGE
    end

    def analyse(path, relatif: path)
      sites = []
      visit(RubyVM::AbstractSyntaxTree.parse_file(path), {}, [], relatif, sites)
      sites.sort_by(&:ligne)
    end

    private

    # La descente porte DEUX choses : les captures visibles à cet endroit, et les
    # plages de reprise qui l'englobent. Un `def` ouvre une portée NEUVE — les
    # locales de l'extérieur n'y entrent pas, et un paramètre qui porte le même
    # nom qu'une capture d'ailleurs ne doit surtout pas être accusé. Un bloc, lui,
    # hérite : c'est la règle de Ruby, et c'est ce que fait un `test "…" do`.
    def visit(node, captures, resumptions, file, sites)
      return unless node.is_a?(RubyVM::AbstractSyntaxTree::Node)

      case node.type
      when :DEFN, :DEFS, :CLASS, :MODULE, :SCLASS
        captures = {}
      when :LASGN, :DASGN, :DASGN_CURR
        name, value = node.children
        (captures[name] ||= []) << node.first_lineno if capture?(value)
      when :ITER
        call, = node.children
        resumptions += [ node.first_lineno..node.last_lineno ] if call && mid(call) == RESUME_FROM
      when :CALL, :FCALL
        if SCRIPTS.include?(mid(node))
          nodes_passed_to_script(node).each do |the_name, row|
            capture = (captures[the_name] || []).select { |candidate| candidate <= row }.max
            next if capture.nil?
            next if resumptions.any? { |range| range.cover?(capture) && range.cover?(row) }

            sites << Site.new(fichier: file, ligne: row, variable: the_name, capture_ligne: capture)
          end
        end
      end

      node.children.each { |child| visit(child, captures, resumptions, file, sites) }
    end

    def mid(node)
      case node.type
      when :CALL, :OPCALL then node.children[1]
      when :FCALL, :VCALL then node.children[0]
      end
    end

    # `find(…)`, `first(…)`, `zone.find(…)` — et rien d'autre : `find_by` d'Active
    # Record n'est pas dans la liste, et ne rend d'ailleurs pas de nœud DOM.
    def capture?(node)
      return false unless node.is_a?(RubyVM::AbstractSyntaxTree::Node)
      return false unless %i[CALL FCALL].include?(node.type)

      CAPTURED.include?(mid(node))
    end

    # Les arguments d'un script, LE PREMIER MIS À PART (c'est le code JS). On rend
    # le nom de la variable locale dès qu'un argument est cette variable, ou son
    # `.native`, ou un élément qu'on en tire (`lignes[0]`).
    def nodes_passed_to_script(call)
      args = call.type == :CALL ? call.children[2] : call.children[1]
      return [] unless args.is_a?(RubyVM::AbstractSyntaxTree::Node) && args.type == :LIST

      args.children.compact.drop(1).filter_map do |arg|
        name = variable_locale(arg)
        [ name, call.first_lineno ] if name
      end
    end

    def variable_locale(node)
      return nil unless node.is_a?(RubyVM::AbstractSyntaxTree::Node)

      case node.type
      when :LVAR, :DVAR then node.children[0]
      when :CALL, :OPCALL then variable_locale(node.children[0]) # el.native, lignes[0]
      end
    end
  end
end
