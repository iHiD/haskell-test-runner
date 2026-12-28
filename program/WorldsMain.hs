{-# LANGUAGE ScopedTypeVariables #-}

-- bin/build-program.sh builds the program with -main-is WorldsMain.run, so
-- this wraps the student's main. When an exception escapes it, the program
-- sends it as @error_raised on the calls pipe, with one @error_frame_added for
-- each place in the student's files on its call stack, and then fails as it
-- would have without this module.
module WorldsMain (run) where

import Control.Exception
import Data.Char (isDigit, isSpace)
import Data.List (dropWhileEnd, isInfixOf, isPrefixOf, isSuffixOf)
import Data.Typeable (typeOf)
import GHC.IO.Handle.FD (fdToHandle)
import System.Exit (ExitCode)
import System.IO
import qualified Main

run :: IO ()
run = Main.main `catch` report

report :: SomeException -> IO ()
report e@(SomeException inner)
  -- exitWith and exitSuccess throw an ExitCode.
  | Just (_ :: ExitCode) <- fromException e = throwIO e
  | otherwise = do
      _ <- try (hFlush stdout) :: IO (Either SomeException ())
      _ <- try (send (describe (show (typeOf inner)) e)) :: IO (Either SomeException ())
      throwIO e

data Report = Report
  { reportType :: String,
    reportMessage :: String,
    reportRaw :: String,
    reportFrames :: [Frame]
  }

-- A place in one of the student's files, and the function that the place is in, if the stack names it.
data Frame = Frame {frameFile :: String, frameLine :: Int, frameColumn :: Int, frameFunction :: String}

describe :: String -> SomeException -> Report
describe typeName e = trimmed $ case fromException e of
  Just (ErrorCallWithLocation message stack) ->
    Report typeName message (displayException e) (framesOf stack)
  _ -> case locationPrefix (displayException e) of
    -- A failed pattern match names its place in front of the message: "Main.hs:4:1-14: Non-exhaustive patterns in function pick".
    Just (frame, message) -> Report typeName message (displayException e) [frame]
    Nothing -> Report typeName (displayException e) (displayException e) []

trimmed :: Report -> Report
trimmed r = r {reportMessage = trim (reportMessage r), reportRaw = trim (reportRaw r)}
  where
    trim = dropWhileEnd isSpace

-- Reads GHC's call stack text, which lists the innermost call first:
--   error, called at Main.hs:7:24 in main:Main
--   walk, called at Main.hs:12:3 in main:Main
-- A call at a place is inside the function named on the next entry.
framesOf :: String -> [Frame]
framesOf stack = [frame | (entry, outer) <- zip entries (map Just (drop 1 entries) ++ [Nothing]), Just frame <- [place entry outer]]
  where
    entries = [words (map (\c -> if c == ',' then ' ' else c) l) | l <- lines stack, "called at" `isInfixOf` l]
    place (_ : "called" : "at" : location : "in" : unit : _) outer
      | "main:" `isPrefixOf` unit, not ("WorldsMain.hs" `isPrefixOf` location) =
          fmap (\f -> f {frameFunction = maybe "" functionName outer}) (parseLocation location)
    place _ _ = Nothing
    functionName (name : _) = name
    functionName [] = ""

-- Reads "Main.hs:12:3" or "Main.hs:4:1-14".
parseLocation :: String -> Maybe Frame
parseLocation location = case splitOn ':' location of
  (file : line : column : _)
    | ".hs" `isSuffixOf` file, all isDigit line, not (null line) ->
        Just (Frame file (read line) (readNumber column) "")
  _ -> Nothing
  where
    readNumber s = case takeWhile isDigit s of
      "" -> 0
      digits -> read digits

locationPrefix :: String -> Maybe (Frame, String)
locationPrefix text = case break (== ' ') text of
  (location, ' ' : message) | ":" `isSuffixOf` location -> fmap (\f -> (f, message)) (parseLocation location)
  _ -> Nothing

splitOn :: Char -> String -> [String]
splitOn c s = case break (== c) s of
  (part, []) -> [part]
  (part, _ : rest) -> part : splitOn c rest

-- bin/run-program.sh opens the calls pipe on file descriptor 9.
send :: Report -> IO ()
send r = do
  pipe <- fdToHandle 9
  hSetEncoding pipe utf8
  let line = case [f | f <- reportFrames r, frameFile f == "Main.hs"] of
        (f : _) -> show (frameLine f)
        [] -> ""
      column = case [f | f <- reportFrames r, frameFile f == "Main.hs"] of
        (f : _) -> ["start_column", show (frameColumn f)]
        [] -> []
  hPutStr pipe (event ("@error_raised" : "runtime" : line : reportType r : reportMessage r : column ++ ["raw", reportRaw r]))
  mapM_ (\f -> hPutStr pipe (event ["@error_frame_added", show (frameLine f), frameFile f, frameFunction f])) (reportFrames r)
  hFlush pipe

event :: [String] -> String
event fields = foldr1 (\a b -> a ++ "\t" ++ b) (map escape fields) ++ "\n"

escape :: String -> String
escape = concatMap $ \c -> case c of
  '\\' -> "\\\\"
  '\t' -> "\\t"
  '\n' -> "\\n"
  '\r' -> "\\r"
  _ -> [c]
