module TypeSafe
  # Toute panne de Jev (HTTP, délai, réponse illisible) : la documentation la
  # note sur la source concernée et continue avec les autres.
  class Error < StandardError; end
end
