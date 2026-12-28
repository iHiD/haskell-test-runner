import GHC.Stack (HasCallStack)

walk :: HasCallStack => Int -> Int
walk steps
  | steps > 2 = error "too far"
  | otherwise = steps

main :: IO ()
main = do
  print (walk 1)
  print (walk 3)
