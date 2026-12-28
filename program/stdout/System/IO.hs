{-# LANGUAGE PackageImports #-}

-- GHC uses this module in place of base's System.IO, because it sits beside
-- the student's code. It has the print functions of Prelude.hs, and versions
-- of hPutStr, hPutStrLn and hPrint that send what they write to stdout as events.
module System.IO (module B, putStrLn, putStr, print, hPutStr, hPutStrLn, hPrint) where

import "base" System.IO as B hiding (hPrint, hPutStr, hPutStrLn, print, putStr, putStrLn)
import GHC.Stack (HasCallStack, callStack)
import WorldsStdout (writtenTo)

hPutStr :: HasCallStack => Handle -> String -> IO ()
hPutStr = writtenTo callStack

hPutStrLn :: HasCallStack => Handle -> String -> IO ()
hPutStrLn h s = writtenTo callStack h (s ++ "\n")

hPrint :: (HasCallStack, Show a) => Handle -> a -> IO ()
hPrint h x = writtenTo callStack h (show x ++ "\n")
