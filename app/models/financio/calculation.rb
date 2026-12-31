# « D'où vient ce chiffre ? » — le détail d'un montant de la lentille Finances
# (CA du 2026-10-26). Eric : « il y a beaucoup d'endroits où le calcul n'est
# pas explicité » ; seul le graphique du Design Lab le donnait au survol.
# Michael : « partout où il y a des montants avec des calculs, cette petite
# pop-up ; et cliquer, avoir une pop-up plus grande : tu restes sur la page,
# mais tu as le détail d'où ça vient ».
#
# Un `Calcul` ne calcule rien : il RACONTE un chiffre que le modèle a déjà
# calculé, ligne par ligne, avec l'opération qui relie chaque ligne à la
# suivante. Le survol en montre les premières lignes ; le clic les montre
# toutes, avec la note de méthode et les liens vers les pièces ou le
# reporting du projet. Les montants restent en centimes jusqu'à la vue, qui
# les formate comme le reste de l'écran (`FinancioHelper#eur`).
module Financio
  class Calculation
    # `op` : l'opération qui fait entrer la ligne dans le calcul — "+", "−",
    # "÷", "×", ou nil pour une ligne de liste (une pièce parmi d'autres).
    # `cents` ou `value` (un texte déjà formaté : des heures, des mois, des m²).
    Line = Struct.new(:label, :cents, :value, :op, :href, :hint, keyword_init: true)
    Link = Struct.new(:label, :href, keyword_init: true)

    # Au survol, pas plus : la bulle se lit d'un coup d'œil, le détail est au clic.
    HOVER_LINES = 5
    # Au clic, une liste de pièces s'arrête là, suivie de « et N autres ».
    PANEL_LINES = 12

    attr_reader :title, :lines, :result, :note, :links, :more

    def initialize(title:, lines: [], result: nil, note: nil, links: [], more: 0)
      @title = title
      @lines = lines.compact
      @result = result
      @note = note
      @links = links.compact
      @more = more.to_i
    end

    def line(**attrs) = Line.new(**attrs)
    def self.line(**attrs) = Line.new(**attrs)
    def self.link(label, href) = Link.new(label: label, href: href)

    def hover_lines = lines.first(HOVER_LINES)
    def hover_more = [ lines.size - HOVER_LINES, 0 ].max + more
    def panel_lines = lines.first(PANEL_LINES)
    def panel_more = [ lines.size - PANEL_LINES, 0 ].max + more
  end
end
