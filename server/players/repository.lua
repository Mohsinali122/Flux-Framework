-- Stage 6 persists no Player Runtime state. This repository keeps the domain
-- boundary consistent without introducing a table or direct SQL dependency.
Flux.PlayerRepository = Flux.Repository:Create('players')

if Flux.Logger and Flux.Logger.Debug then
    Flux.Logger:Debug('Player', 'Player repository module loaded.')
end
