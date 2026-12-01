module TypeSafe
  # Pas de TYPESAFE_API_KEY sur ce serveur : on ne peut rien juger, la
  # documentation échoue avec un message qui le dit.
  class MissingKey < Error; end
end
