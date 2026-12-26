module Interop (exec) where

import Control.Concurrent.MVar (MVar, newMVar, withMVar)
import Control.Exception (IOException, try)
import Data.List (intercalate)
import GHC.IO.Handle.FD (openFileBlocking)
import GHC.Stack (HasCallStack, callStack, getCallStack, srcLocStartLine)
import System.Environment (getEnv)
import System.Exit (ExitCode (..))
import System.IO
import System.IO.Unsafe (unsafePerformIO)
import System.Posix.Process (exitImmediately)

type Pipes = (Handle, Handle)

-- Haskell runs nothing when a module loads, so the pipes open on the first call.
-- openFile doesn't wait for the other end of a pipe, so a read could find no writer yet and report the end of the file.
{-# NOINLINE pipes #-}
pipes :: MVar Pipes
pipes = unsafePerformIO $ do
  calls <- getEnv "INTEROP_CALLS" >>= \path -> openFileBlocking path WriteMode
  replies <- getEnv "INTEROP_REPLIES" >>= \path -> openFileBlocking path ReadMode
  _ <- send (calls, replies) "program_started" 0 []
  newMVar (calls, replies)

-- exitImmediately throws no exception, so no handler or bracket in the student's code runs.
stop :: ExitCode -> IO a
stop code = do
  _ <- try (hFlush stdout >> hFlush stderr) :: IO (Either IOException ())
  _ <- exitImmediately code
  ioError (userError "The program didn't stop.")

send :: Pipes -> String -> Int -> [String] -> IO String
send (calls, replies) name line args = do
  hPutStrLn calls (intercalate "\t" (name : show line : args))
  hFlush calls
  reply <- try (hGetLine replies) :: IO (Either IOException String)
  case break (== '\t') <$> reply of
    Right ("ok", value) -> return (drop 1 value)
    Right ("done", _) -> stop ExitSuccess
    _ -> stop (ExitFailure 1)

-- Sends a call and returns the reply's value.
-- The first entry in the call stack is the library's call to exec, and the second is the call to the library's function.
exec :: HasCallStack => String -> [String] -> IO String
exec name args = withMVar pipes $ \connected -> send connected name line args
  where
    line = case getCallStack callStack of
      (_ : (_, caller) : _) -> srcLocStartLine caller
      _ -> 0
