# Nova écrit en markdown léger ; la spine stocke du HTML (ActionText). Un
# commentaire ou un document qu'elle rédige doit se lire comme s'il avait été
# tapé dans l'éditeur — pas comme un bloc de texte aplati où les titres et les
# listes ont fondu. Convertisseur volontairement borné : titres, listes,
# citations, paragraphes ; l'inline (gras, italique, code, liens, échappement)
# est celui de ChatFormattingHelper — une seule grammaire Nova dans l'app, pas
# un moteur markdown complet à faire dériver.
class NovaHtml
  HEADING = /\A(\#{1,3}) +(.+)\z/
  BULLET = /\A\s*[-*] +/
  NUMBERED = /\A\s*\d+[.)] +/
  QUOTED = /\A> ?/

  def self.format(text)
    text.to_s.strip.split(/\n{2,}/).map { |block| block_html(block) }.join
  end

  def self.block_html(block)
    lines = block.split("\n")
    if lines.all? { |l| l.match?(BULLET) }
      "<ul>#{lines.map { |l| "<li>#{inline(l.sub(BULLET, ''))}</li>" }.join}</ul>"
    elsif lines.all? { |l| l.match?(NUMBERED) }
      "<ol>#{lines.map { |l| "<li>#{inline(l.sub(NUMBERED, ''))}</li>" }.join}</ol>"
    elsif lines.all? { |l| l.match?(QUOTED) }
      "<blockquote>#{inline(lines.map { |l| l.sub(QUOTED, '') }.join("\n"))}</blockquote>"
    elsif lines.size == 1 && (heading = lines.first.match(HEADING))
      "<h2>#{inline(heading[2])}</h2>"
    else
      "<p>#{inline(block)}</p>"
    end
  end

  # chat_body échappe le HTML puis pose l'inline (gras, code, liens) — le corps
  # d'un modèle ne doit jamais atteindre ActionText sans être passé par là.
  def self.inline(text)
    ApplicationController.helpers.chat_body(text)
  end
end
