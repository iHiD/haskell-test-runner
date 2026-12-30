import Control.Monad (forM_, when)

double :: Int -> Int
double n = n * 2

countdown :: Int -> IO ()
countdown 0 = putStrLn "liftoff"
countdown n = print n >> countdown (n - 1)

describe :: Maybe Int -> String
describe m = case m of
  Just x -> "got " ++ show x
  Nothing -> "nothing"

main :: IO ()
main = do
  let x = double 3
  ahead <- pure True
  when ahead (putStrLn "ahead")
  forM_ [1, 2 :: Int] $ \i ->
    print i
  f <- pure (+ 1)
  print (f x)
  putStrLn (describe (Just x))
  countdown 1
