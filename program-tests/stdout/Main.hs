import System.IO

say :: String -> IO ()
say s = putStrLn s

main :: IO ()
main = do
  putStr "a\tb"
  print (1 + 2 :: Int)
  mapM_ print [4, 5 :: Int]
  say "from a helper"
  hPutStrLn stdout "to stdout"
  hPutStrLn stderr "to stderr"
