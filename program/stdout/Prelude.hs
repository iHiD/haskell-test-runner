{-# LANGUAGE PackageImports #-}

-- GHC uses this module in place of base's Prelude, because it sits beside the
-- student's code. Its print functions take HasCallStack, so each one knows the
-- line that called it.
module Prelude (module P, putStrLn, putStr, print) where

import "base" Prelude as P hiding (print, putStr, putStrLn)
import qualified "base" Prelude as B
import GHC.Stack (HasCallStack, callStack)
import WorldsStdout (written)

putStrLn :: HasCallStack => String -> IO ()
putStrLn s = written callStack (s ++ "\n")

putStr :: HasCallStack => String -> IO ()
putStr = written callStack

print :: (HasCallStack, Show a) => a -> IO ()
print x = written callStack (B.show x ++ "\n")
