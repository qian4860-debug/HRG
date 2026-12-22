function ids=ids8788(j)
if j==8,ids=[-3:-1 1 9 120 121 123 125 76:81 110:115 20:59];return;end
if j>=6,ids=extra88();else,ids=[-3:14 70:84 20:65 90:95];end
if j==2,ids=[ids 120:128];end
if ismember(j,[2 3 6 7]),ids=[ids 110:115];end
end
