{-# LANGUAGE NoImplicitPrelude #-}
{-# LANGUAGE PackageImports #-}

-- Sends the text of each print as @stdout_written on the calls pipe, with the
-- line of Main.hs that printed it. Prelude.hs and System/IO.hs, which
-- bin/build-program.sh puts beside the student's code, call it.
module WorldsStdout (written, writtenTo) where

import "base" Prelude
import Control.Exception (SomeException, try)
import GHC.IO.Handle.FD (fdToHandle)
import GHC.Stack (CallStack, getCallStack, srcLocFile, srcLocStartLine)
import qualified "base" System.IO as IO
import System.IO.Unsafe (unsafePerformIO)

-- bin/run-program.sh opens the calls pipe on file descriptor 9.
-- If it isn't open, as when the program runs on its own, prints go to stdout as usual.
{-# NOINLINE pipe #-}
pipe :: Maybe IO.Handle
pipe = unsafePerformIO $ do
  opened <- try (fdToHandle 9) :: IO (Either SomeException IO.Handle)
  case opened of
    Right h -> do
      IO.hSetEncoding h IO.utf8
      return (Just h)
    Left _ -> return Nothing

-- The call stack's first entry is the call to the print function.
-- A helper with its own HasCallStack constraint adds the place that called it.
written :: CallStack -> String -> IO ()
written stack text = case pipe of
  Nothing -> IO.putStr text
  Just h -> do
    IO.hPutStr h ("@stdout_written\t" ++ line ++ "\t" ++ escape text ++ "\n")
    IO.hFlush h
  where
    line = case [srcLocStartLine loc | (_, loc) <- getCallStack stack, srcLocFile loc == "Main.hs"] of
      (n : _) -> show n
      [] -> ""

-- Writes to any handle, and sends what goes to stdout as an event.
writtenTo :: CallStack -> IO.Handle -> String -> IO ()
writtenTo stack h text
  | h == IO.stdout = written stack text
  | otherwise = IO.hPutStr h text

escape :: String -> String
escape = concatMap $ \c -> case c of
  '\\' -> "\\\\"
  '\t' -> "\\t"
  '\n' -> "\\n"
  '\r' -> "\\r"
  _ -> [c]
