{-# LANGUAGE FlexibleInstances #-}

-- The calls that the line-trace plugin (WorldsPlugin) puts into the student's
-- Main.hs. They send @line_started and @variable_changed on the calls pipe.
module WorldsTrace (line, vars, enter, value, Value) where

import Control.Exception (SomeException, evaluate, try)
import Data.IORef (IORef, atomicModifyIORef', newIORef)
import Data.List (intercalate)
import GHC.IO.Handle.FD (fdToHandle)
import System.IO (BufferMode (..), Handle, hFlush, hPutStr, hSetBuffering, hSetEncoding, utf8)
import System.IO.Unsafe (unsafePerformIO)
import System.Timeout (timeout)

-- bin/run-program.sh opens the calls pipe on file descriptor 9.
-- If it isn't open, as when the program runs on its own, nothing is sent.
{-# NOINLINE pipe #-}
pipe :: Maybe Handle
pipe = unsafePerformIO $ do
  opened <- try (fdToHandle 9) :: IO (Either SomeException Handle)
  case opened of
    Right h -> do
      hSetEncoding h utf8
      hSetBuffering h (BlockBuffering Nothing)
      return (Just h)
    Left _ -> return Nothing

-- After this many lines, the program sends @lines_stopped and runs on untraced.
lineLimit :: Int
lineLimit = 10000

{-# NOINLINE linesSent #-}
linesSent :: IORef Int
linesSent = unsafePerformIO (newIORef 0)

-- The world's library writes to the pipe through its own handle, so each event is flushed at once.
send :: [String] -> IO ()
send fields = case pipe of
  Nothing -> return ()
  Just h -> do
    hPutStr h (intercalate "\t" (map escape fields) ++ "\n")
    hFlush h

tracing :: IO Bool
tracing = case pipe of
  Nothing -> return False
  Just _ -> (< lineLimit) <$> atomicModifyIORef' linesSent (\n -> (n, n))

-- This line is about to run.
line :: Int -> IO ()
line n = do
  count <- atomicModifyIORef' linesSent (\c -> (c + 1, c))
  case pipe of
    Just _
      | count < lineLimit -> send ["@line_started", show n]
      | count == lineLimit -> send ["@lines_stopped", show n]
    _ -> return ()

-- A variable's name and its value, shown when it is sent.
data Value = Value String String

value :: Show a => String -> a -> Value
value name x = Value name (show x)

-- Shows a value, forcing it now. A value that fails, is very long or takes
-- too long to compute is cut short or left out, so tracing never stops the program.
display :: String -> IO (Maybe String)
display shown = do
  result <- try (timeout 20000 (evaluate (forceString (take 200 shown)))) :: IO (Either SomeException (Maybe String))
  return $ case result of
    Right (Just s) -> Just (if length s == 200 then s ++ "…" else s)
    _ -> Nothing
  where
    forceString s = length s `seq` s

-- The line set these variables.
sendValues :: Int -> [Value] -> IO ()
sendValues n values = do
  on <- tracing
  if on
    then mapM_ (\(Value name shown) -> display shown >>= maybe (return ()) (\s -> send ["@variable_changed", show n, name, s])) values
    else return ()

-- This line set these variables.
vars :: Int -> [Value] -> IO ()
vars = sendValues

-- The plugin wraps right-hand sides in enter. An IO action sends its line,
-- unless that is 0, and the values its line set, each time it runs. Any other
-- value sends them when it is first used, because that is when Haskell computes it.
class Enter a where
  enter :: Int -> Int -> [Value] -> a -> a

instance Enter (IO b) where
  enter announced clause values io = start announced clause values >> io

instance {-# INCOHERENT #-} Enter a where
  enter announced clause values x = unsafePerformIO (start announced clause values) `seq` x

{-# NOINLINE start #-}
start :: Int -> Int -> [Value] -> IO ()
start announced clause values
  | announced == 0 = sendValues clause values
  -- A change names its line, so the line starts first when the two are the same.
  | announced == clause = line announced >> sendValues clause values
  | otherwise = sendValues clause values >> line announced

escape :: String -> String
escape = concatMap $ \c -> case c of
  '\\' -> "\\\\"
  '\t' -> "\\t"
  '\n' -> "\\n"
  '\r' -> "\\r"
  _ -> [c]
