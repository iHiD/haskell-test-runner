module Maze where

import GHC.Stack (HasCallStack)
import qualified Interop

-- HasCallStack gives each call the line of the code that makes it.

move :: HasCallStack => IO ()
move = () <$ Interop.exec "move" []

turnLeft :: HasCallStack => IO ()
turnLeft = () <$ Interop.exec "turn_left" []

turnRight :: HasCallStack => IO ()
turnRight = () <$ Interop.exec "turn_right" []

canMove :: HasCallStack => IO Bool
canMove = (== "true") <$> Interop.exec "can_move" []

canTurnLeft :: HasCallStack => IO Bool
canTurnLeft = (== "true") <$> Interop.exec "can_turn_left" []

canTurnRight :: HasCallStack => IO Bool
canTurnRight = (== "true") <$> Interop.exec "can_turn_right" []
