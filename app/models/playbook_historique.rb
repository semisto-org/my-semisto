# L'historique d'une page du Playbook : chaque modification, qui l'a faite,
# quand, et ce qui a changé (mots retirés, mots ajoutés).
#
# Une `PlaybookPageVersion` garde l'état d'AVANT une modification, signée par
# qui a modifié. L'état d'APRÈS est la version suivante, ou la page actuelle
# pour la plus récente.
class PlaybookHistorique
  Entree = Data.define(:auteur, :quand, :titre_avant, :titre_apres, :morceaux)
  Morceau = Data.define(:genre, :texte) # genre : :egal, :retire, :ajoute

  def initialize(page_recording)
    @recording = page_recording
    @page = page_recording.recordable
  end

  def entrees
    versions = @page.versions.includes(:author).to_a # plus récente d'abord
    after = [ @recording.title, texte(@page.body.to_s) ]
    versions.map do |v|
      before = [ v.title, texte(v.body) ]
      entry = Entree.new(auteur: v.author, quand: v.created_at, titre_avant: before[0], titre_apres: after[0],
                          morceaux: self.class.diff(before[1], after[1]))
      after = before
      entry
    end
  end

  # Diff mot à mot (plus longue sous-séquence commune), regroupé en morceaux.
  # Au-delà de 4 000 mots de part et d'autre, on compare paragraphe par
  # paragraphe pour rester rapide.
  def self.diff(before, after)
    unit = before.split.size > 4000 || after.split.size > 4000 ? /(?<=\n)/ : /(\s+)/
    a = before.split(unit).reject(&:empty?)
    b = after.split(unit).reject(&:empty?)
    regrouper(lcs_ops(a, b))
  end

  def self.lcs_ops(a, b)
    n, m = a.size, b.size
    lengths = Array.new(n + 1) { Array.new(m + 1, 0) }
    (n - 1).downto(0) do |i|
      (m - 1).downto(0) do |j|
        lengths[i][j] = a[i] == b[j] ? lengths[i + 1][j + 1] + 1 : [ lengths[i + 1][j], lengths[i][j + 1] ].max
      end
    end
    ops = []
    i = j = 0
    while i < n && j < m
      if a[i] == b[j]
        ops << [ :egal, a[i] ]; i += 1; j += 1
      elsif lengths[i + 1][j] >= lengths[i][j + 1]
        ops << [ :retire, a[i] ]; i += 1
      else
        ops << [ :ajoute, b[j] ]; j += 1
      end
    end
    a[i..].each { |t| ops << [ :retire, t ] }
    b[j..].each { |t| ops << [ :ajoute, t ] }
    ops
  end

  def self.regrouper(ops)
    ops.chunk_while { |x, y| x[0] == y[0] }.map { |group| Morceau.new(genre: group[0][0], texte: group.map(&:last).join) }
  end

  private

  # Le texte lisible d'un corps HTML : un paragraphe par ligne.
  def texte(html)
    fragment = Nokogiri::HTML::DocumentFragment.parse(html.to_s)
    fragment.css("br").each { |br| br.replace("\n") }
    fragment.css("p, h1, h2, h3, h4, li, div, blockquote, pre").each { |n| n.add_next_sibling("\n") }
    fragment.text.gsub(/[ \t]+/, " ").gsub(/\n\s*\n+/, "\n\n").strip
  end
end
