# Le calcul de CONTRASTE WCAG 2.1, écrit UNE fois.
#
# #894 l'avait posé dans `BackgroundTintContrastTest` pour mesurer les teintes de
# fond ; #1037 en a besoin pour mesurer les surfaces de la barre latérale passée
# au blanc. Deux copies de la même formule auraient divergé au premier
# ajustement — et une formule fausse rendrait TOUS les cas verts, des deux côtés.
#
# La justesse de l'échelle est prouvée sur des couples connus par
# `BackgroundTintContrastTest#l'échelle de contraste est juste`.
module WcagContrastHelper
  # Les teintes de l'app ne sont pas recopiées ici : elles sont LUES dans la
  # feuille qui fait foi. Un token déplacé ou éclairci casse la mesure au lieu de
  # la laisser mentir sur une valeur périmée.
  TOKENS_CSS = Rails.root.join("app/assets/tailwind/application.css")

  def token(nom)
    @tokens_css ||= TOKENS_CSS.read
    valeur = @tokens_css[/^\s*--color-#{Regexp.escape(nom)}:\s*(#[0-9a-fA-F]{3,8})\s*;/, 1]
    raise "token --color-#{nom} introuvable dans #{TOKENS_CSS}" if valeur.nil?

    valeur.downcase
  end

  def rgb(hex)
    hex.delete_prefix("#").scan(/../).map { |c| c.to_i(16) / 255.0 }
  end

  # Luminance relative WCAG 2.1 — linéarisation sRGB puis pondération.
  def luminance(hex)
    r, g, b = rgb(hex).map { |c| c <= 0.03928 ? c / 12.92 : ((c + 0.055) / 1.055)**2.4 }
    (0.2126 * r) + (0.7152 * g) + (0.0722 * b)
  end

  def contraste(a, b)
    l1, l2 = [ luminance(a), luminance(b) ].minmax.reverse
    ((l1 + 0.05) / (l2 + 0.05)).round(2)
  end
end
