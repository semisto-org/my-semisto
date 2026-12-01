module Legacy
  # Aides de mise en forme HTML pour les corps ActionText GÉNÉRÉS par les
  # importeurs (métadonnées de documents, archives aplaties Knowledge/Stratégie).
  # Fidélité texte, jamais de HTML non échappé : tout texte legacy passe par
  # `h` — seul le squelette (<p>/<br>/<strong>) est produit par nous.
  module Flatten
    module_function

    def h(text) = ERB::Util.html_escape(text.to_s)

    # Texte brut → paragraphes HTML : double saut de ligne = nouveau <p>,
    # simple saut = <br>. Chaîne vide → "" (jamais un <p> vide).
    def paragraphs(text)
      text.to_s.strip.split(/\r?\n\s*\r?\n/).filter_map { |para|
        lines = para.strip.split(/\r?\n/).map { |l| h(l) }
        "<p>#{lines.join('<br>')}</p>" unless para.strip.empty?
      }.join
    end

    # Ligne de métadonnée « <strong>Label :</strong> valeur » — "" si valeur vide.
    def line(label, value)
      v = value.to_s.strip
      v.empty? ? "" : "<p><strong>#{h(label)} :</strong> #{h(v)}</p>"
    end
  end
end
