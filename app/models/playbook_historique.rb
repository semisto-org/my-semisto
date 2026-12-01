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
    apres = [ @recording.title, texte(@page.body.to_s) ]
    versions.map do |v|
      avant = [ v.title, texte(v.body) ]
      entree = Entree.new(auteur: v.author, quand: v.created_at, titre_avant: avant[0], titre_apres: apres[0],
                          morceaux: self.class.diff(avant[1], apres[1]))
      apres = avant
      entree
    end
  end

  # Diff mot à mot (plus longue sous-séquence commune), regroupé en morceaux.
  # Au-delà de 4 000 mots de part et d'autre, on compare paragraphe par
  # paragraphe pour rester rapide.
  def self.diff(avant, apres)
    unite = avant.split.size > 4000 || apres.split.size > 4000 ? /(?<=\n)/ : /(\s+)/
    a = avant.split(unite).reject(&:empty?)
    b = apres.split(unite).reject(&:empty?)
    regrouper(lcs_ops(a, b))
  end

  def self.lcs_ops(a, b)
    n, m = a.size, b.size
    longueurs = Array.new(n + 1) { Array.new(m + 1, 0) }
    (n - 1).downto(0) do |i|
      (m - 1).downto(0) do |j|
        longueurs[i][j] = a[i] == b[j] ? longueurs[i + 1][j + 1] + 1 : [ longueurs[i + 1][j], longueurs[i][j + 1] ].max
      end
    end
    ops = []
    i = j = 0
    while i < n && j < m
      if a[i] == b[j]
        ops << [ :egal, a[i] ]; i += 1; j += 1
      elsif longueurs[i + 1][j] >= longueurs[i][j + 1]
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
    ops.chunk_while { |x, y| x[0] == y[0] }.map { |groupe| Morceau.new(genre: groupe[0][0], texte: groupe.map(&:last).join) }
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
